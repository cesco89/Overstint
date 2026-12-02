import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("TrackEngine")
struct TrackEngineTests {
    @MainActor
    private static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            Vehicle.self,
            OdometerLog.self,
            MaintenanceComponent.self,
            DocumentDeadline.self,
            ServiceLog.self,
            TrackDay.self,
            TrackSession.self,
            VehicleSetup.self,
            TrackChecklist.self,
            ChecklistItem.self,
            MediaAttachment.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @Test("Computes exact extra track wear bonus k_track * (m - 1)")
    func extraTrackWearFormula() {
        let extraMixed = TrackEngine.extraTrackWear(
            trackUsageAmount: 150,
            multiplier: 4.0,
            isActive: true,
            isPaused: false,
            trackUsageMode: .mixedRoadAndTrack
        )
        #expect(abs(extraMixed - 450) < 1e-9)

        let extraTire = TrackEngine.extraTrackWear(
            trackUsageAmount: 120,
            multiplier: 6.0,
            isActive: true,
            isPaused: false,
            trackUsageMode: .trackOnly
        )
        #expect(abs(extraTire - 600) < 1e-9)
    }

    @Test("Guard cases return zero extra track wear")
    func extraTrackWearGuards() {
        // Paused component
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: 150,
            multiplier: 4.0,
            isActive: true,
            isPaused: true,
            trackUsageMode: .mixedRoadAndTrack
        ) == 0)

        // Inactive component
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: 150,
            multiplier: 4.0,
            isActive: false,
            isPaused: false,
            trackUsageMode: .mixedRoadAndTrack
        ) == 0)

        // Multiplier <= 1.0
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: 150,
            multiplier: 1.0,
            isActive: true,
            isPaused: false,
            trackUsageMode: .mixedRoadAndTrack
        ) == 0)
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: 150,
            multiplier: 0.75,
            isActive: true,
            isPaused: false,
            trackUsageMode: .mixedRoadAndTrack
        ) == 0)

        // Non-positive track usage amount
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: 0,
            multiplier: 4.0,
            isActive: true,
            isPaused: false,
            trackUsageMode: .mixedRoadAndTrack
        ) == 0)
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: -40,
            multiplier: 4.0,
            isActive: true,
            isPaused: false,
            trackUsageMode: .mixedRoadAndTrack
        ) == 0)

        // Road-only vehicle mode
        #expect(TrackEngine.extraTrackWear(
            trackUsageAmount: 150,
            multiplier: 4.0,
            isActive: true,
            isPaused: false,
            trackUsageMode: .roadOnly
        ) == 0)
    }

    @Test("Applying a TrackDay updates odometer, bonus wear, logbook, and is idempotent")
    @MainActor
    func applyTrackDayIsIdempotentAndUpdatesBonusWear() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Panigale V2",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 10_000
        )
        context.insert(vehicle)

        let engineOil = MaintenanceComponent(
            vehicle: vehicle,
            name: "Scheduled Service",
            category: .serviceTagliando,
            triggerMode: .bothFirstWins,
            usageInterval: 10_000,
            timeIntervalMonths: 12,
            lastResetCounter: 10_000,
            trackWearMultiplier: 4.0
        )
        let pausedWinterSet = MaintenanceComponent(
            vehicle: vehicle,
            name: "Winter Tire Set",
            category: .tireSetWinter,
            triggerMode: .usageOnly,
            usageInterval: 40_000,
            lastResetCounter: 10_000,
            isPaused: true,
            trackWearMultiplier: 5.0
        )
        let inactivePads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Old Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 15_000,
            lastResetCounter: 10_000,
            trackWearMultiplier: 4.0,
            isActive: false
        )
        let unityBattery = MaintenanceComponent(
            vehicle: vehicle,
            name: "Battery",
            category: .battery,
            triggerMode: .timeOnly,
            timeIntervalMonths: 36,
            lastResetCounter: 10_000,
            trackWearMultiplier: 1.0
        )
        vehicle.components = [engineOil, pausedWinterSet, inactivePads, unityBattery]

        let trackDate = Date(timeIntervalSince1970: 1_780_000_000)
        let trackDay = TrackDay(
            vehicle: vehicle,
            circuitName: "Mugello",
            date: trackDate,
            trackUsageAmount: 150,
            multiplierApplied: false
        )
        vehicle.trackDays.append(trackDay)

        TrackEngine.applyTrackDay(trackDay, to: vehicle)

        #expect(abs(vehicle.currentCounter - 10_150) < 1e-9)
        #expect(vehicle.odometerLogs.count == 1)
        let recordedLog = try #require(vehicle.odometerLogs.first)
        #expect(recordedLog.source == .trackDay)
        #expect(abs(recordedLog.value - 10_150) < 1e-9)
        #expect(recordedLog.recordedAt == trackDate)
        #expect(recordedLog.note == "Mugello")

        #expect(abs(engineOil.trackWearBonusUsage - 450) < 1e-9)
        #expect(pausedWinterSet.trackWearBonusUsage == 0)
        #expect(inactivePads.trackWearBonusUsage == 0)
        #expect(unityBattery.trackWearBonusUsage == 0)
        #expect(trackDay.multiplierApplied)

        // Second invocation must be completely idempotent
        TrackEngine.applyTrackDay(trackDay, to: vehicle)
        try context.save()

        #expect(abs(vehicle.currentCounter - 10_150) < 1e-9)
        #expect(vehicle.odometerLogs.count == 1)
        #expect(abs(engineOil.trackWearBonusUsage - 450) < 1e-9)
    }

    @Test("Road-only vehicles ignore applyTrackDay")
    @MainActor
    func applyTrackDaySkipsRoadOnlyVehicle() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Daily Golf",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 45_000
        )
        context.insert(vehicle)

        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            lastResetCounter: 40_000,
            trackWearMultiplier: 4.0
        )
        vehicle.components = [component]

        let trackDay = TrackDay(
            vehicle: vehicle,
            circuitName: "Monza",
            trackUsageAmount: 150,
            multiplierApplied: false
        )
        vehicle.trackDays.append(trackDay)

        TrackEngine.applyTrackDay(trackDay, to: vehicle)

        #expect(abs(vehicle.currentCounter - 45_000) < 1e-9)
        #expect(vehicle.odometerLogs.isEmpty)
        #expect(component.trackWearBonusUsage == 0)
        #expect(!trackDay.multiplierApplied)
    }

    @Test("Heat-cycle increments apply only to active unpaused tires when countedAsHeatCycle is true")
    @MainActor
    func heatCycleIncrementsFilterActiveUnpausedTires() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "R6 Track",
            type: .motorcycle,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            currentCounter: 24
        )
        context.insert(vehicle)

        let frontTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Slick",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 12,
            maxHeatCycles: 12
        )
        let rearTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rear Slick",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 8,
            maxHeatCycles: 8
        )
        let customHeatTracked = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rain Tire Set",
            category: .custom,
            triggerMode: .usageOnly,
            usageInterval: 10,
            maxHeatCycles: 10
        )
        let pausedWinterTires = MaintenanceComponent(
            vehicle: vehicle,
            name: "Winter Set",
            category: .tireSetWinter,
            triggerMode: .usageOnly,
            usageInterval: 40_000,
            isPaused: true,
            maxHeatCycles: 20
        )
        let inactiveTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Spare Front Tire",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 12,
            maxHeatCycles: 12,
            isActive: false
        )
        let brakePads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 20
        )
        vehicle.components = [
            frontTire,
            rearTire,
            customHeatTracked,
            pausedWinterTires,
            inactiveTire,
            brakePads
        ]

        TrackEngine.applyHeatCycleIfNeeded(countedAsHeatCycle: false, to: vehicle.components)
        for component in vehicle.components {
            #expect(component.currentHeatCycles == 0)
        }

        TrackEngine.applyHeatCycleIfNeeded(countedAsHeatCycle: true, to: vehicle.components)
        try context.save()

        #expect(frontTire.currentHeatCycles == 1)
        #expect(rearTire.currentHeatCycles == 1)
        #expect(customHeatTracked.currentHeatCycles == 1)
        #expect(pausedWinterTires.currentHeatCycles == 0)
        #expect(inactiveTire.currentHeatCycles == 0)
        #expect(brakePads.currentHeatCycles == 0)
    }

    @Test("Identical setups produce empty Setup Diffs")
    func setupDiffIdenticalSetupsReturnsEmpty() {
        let baseline = TrackEngine.SetupSnapshot(
            forkCompressionClicks: 12,
            forkReboundClicks: 10,
            forkPreloadTurns: 4.5,
            forkHeightMm: 5.0,
            shockCompressionClicks: 11,
            shockReboundClicks: 10,
            shockPreloadTurns: 6.0,
            targetColdFrontBar: 2.3,
            targetColdRearBar: 2.1,
            targetHotFrontBar: 2.5,
            targetHotRearBar: 2.3,
            frontSprocketTeeth: 16,
            rearSprocketTeeth: 45,
            engineMap: "Road",
            tractionControlLevel: "3",
            engineBrakeLevel: "2",
            antiWheelieLevel: "2"
        )

        #expect(TrackEngine.computeSetupDiff(
            target: baseline,
            baseline: baseline,
            pressureUnit: .bar,
            language: .en
        ).isEmpty)
        #expect(TrackEngine.computeSetupDiff(
            target: baseline,
            baseline: baseline,
            pressureUnit: .psi,
            language: .it
        ).isEmpty)
    }

    @Test("Setup Diff emits signed deltas, A -> B transitions, bilingual labels, and pressure units")
    func setupDiffEmitsSignedDeltasTransitionsAndBilingualLabels() throws {
        let baseline = TrackEngine.SetupSnapshot(
            forkCompressionClicks: 12,
            forkReboundClicks: 10,
            shockCompressionClicks: 10,
            shockReboundClicks: 10,
            targetColdFrontBar: 2.30,
            frontSprocketTeeth: 16,
            rearSprocketTeeth: 45,
            engineMap: "Road",
            tractionControlLevel: "3"
        )
        let trackTarget = TrackEngine.SetupSnapshot(
            forkCompressionClicks: 8,
            forkReboundClicks: 10,
            shockCompressionClicks: 10,
            shockReboundClicks: 12,
            targetColdFrontBar: 2.10,
            frontSprocketTeeth: 15,
            rearSprocketTeeth: 45,
            engineMap: "Race",
            tractionControlLevel: "3"
        )

        let enBarDiffs = TrackEngine.computeSetupDiff(
            target: trackTarget,
            baseline: baseline,
            pressureUnit: .bar,
            language: .en
        )
        let itBarDiffs = TrackEngine.computeSetupDiff(
            target: trackTarget,
            baseline: baseline,
            pressureUnit: .bar,
            language: .it
        )

        let expectedIDs = [
            "forkCompressionClicks",
            "shockReboundClicks",
            "targetColdFrontBar",
            "sprockets",
            "engineMap"
        ]
        #expect(enBarDiffs.map(\.id) == expectedIDs)
        #expect(itBarDiffs.map(\.id) == expectedIDs)

        for (enItem, itItem) in zip(enBarDiffs, itBarDiffs) {
            #expect(!enItem.label.isEmpty)
            #expect(!itItem.label.isEmpty)
            #expect(enItem.label != itItem.label)
            #expect(!enItem.label.contains("."))
            #expect(!itItem.label.contains("."))
            #expect(!enItem.formattedSummary.contains("track.diff."))
            #expect(!itItem.formattedSummary.contains("track.diff."))
            #expect(!enItem.formattedSummary.contains("unit."))
            #expect(!itItem.formattedSummary.contains("unit."))
        }

        let enFork = try #require(enBarDiffs.first { $0.id == "forkCompressionClicks" })
        let itFork = try #require(itBarDiffs.first { $0.id == "forkCompressionClicks" })
        #expect(enFork.formattedSummary.contains("-4"))
        #expect(itFork.formattedSummary.contains("-4"))
        #expect(enFork.formattedSummary.contains("clicks"))
        #expect(itFork.formattedSummary.contains("click"))

        let enShock = try #require(enBarDiffs.first { $0.id == "shockReboundClicks" })
        let itShock = try #require(itBarDiffs.first { $0.id == "shockReboundClicks" })
        #expect(enShock.formattedSummary.contains("+2"))
        #expect(itShock.formattedSummary.contains("+2"))

        let enSprockets = try #require(enBarDiffs.first { $0.id == "sprockets" })
        let itSprockets = try #require(itBarDiffs.first { $0.id == "sprockets" })
        #expect(enSprockets.formattedSummary.contains("16/45 → 15/45"))
        #expect(itSprockets.formattedSummary.contains("16/45 → 15/45"))

        let enMap = try #require(enBarDiffs.first { $0.id == "engineMap" })
        let itMap = try #require(itBarDiffs.first { $0.id == "engineMap" })
        #expect(enMap.formattedSummary.contains("Road → Race"))
        #expect(itMap.formattedSummary.contains("Road → Race"))

        let enBarPressure = try #require(enBarDiffs.first { $0.id == "targetColdFrontBar" })
        let itBarPressure = try #require(itBarDiffs.first { $0.id == "targetColdFrontBar" })
        #expect(enBarPressure.formattedSummary.contains("bar"))
        #expect(itBarPressure.formattedSummary.contains("bar"))
        #expect(enBarPressure.formattedSummary.contains("-0.2"))
        #expect(itBarPressure.formattedSummary.contains("-0,2"))

        // Verify psi conversion output
        let enPsiDiffs = TrackEngine.computeSetupDiff(
            target: trackTarget,
            baseline: baseline,
            pressureUnit: .psi,
            language: .en
        )
        let itPsiDiffs = TrackEngine.computeSetupDiff(
            target: trackTarget,
            baseline: baseline,
            pressureUnit: .psi,
            language: .it
        )
        let enPsiPressure = try #require(enPsiDiffs.first { $0.id == "targetColdFrontBar" })
        let itPsiPressure = try #require(itPsiDiffs.first { $0.id == "targetColdFrontBar" })
        #expect(enPsiPressure.formattedSummary.contains("psi"))
        #expect(itPsiPressure.formattedSummary.contains("psi"))
        #expect(!enPsiPressure.formattedSummary.contains("bar"))
        #expect(enPsiPressure.baselineDisplay.contains("33.4 psi"))
        #expect(enPsiPressure.targetDisplay.contains("30.5 psi"))
        #expect(itPsiPressure.baselineDisplay.contains("33,4 psi"))
        #expect(itPsiPressure.targetDisplay.contains("30,5 psi"))
    }

    @Test("VehicleSetup SwiftData adapter matches SetupSnapshot Setup Diff")
    @MainActor
    func setupDiffModelAdapter() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "RSV4",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack
        )
        context.insert(vehicle)

        let roadBaseline = VehicleSetup(
            vehicle: vehicle,
            name: "Road Baseline",
            isRoadBaseline: true,
            forkCompressionClicks: 14,
            targetColdRearBar: 2.5,
            tractionControlLevel: "4"
        )
        let mugelloSetup = VehicleSetup(
            vehicle: vehicle,
            name: "Mugello Dry",
            circuitName: "Mugello",
            isRoadBaseline: false,
            forkCompressionClicks: 10,
            targetColdRearBar: 1.9,
            tractionControlLevel: "2"
        )
        vehicle.setups = [roadBaseline, mugelloSetup]
        try context.save()

        let modelDiffs = TrackEngine.computeSetupDiff(
            target: mugelloSetup,
            baseline: roadBaseline,
            pressureUnit: .bar,
            language: .it
        )
        #expect(modelDiffs.map(\.id) == [
            "forkCompressionClicks",
            "targetColdRearBar",
            "tractionControlLevel"
        ])
        #expect(modelDiffs[0].formattedSummary.contains("-4"))
        #expect(modelDiffs[1].formattedSummary.contains("-0,6"))
        #expect(modelDiffs[2].formattedSummary.contains("4 → 2"))
    }
}
