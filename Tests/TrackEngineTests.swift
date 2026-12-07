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

    @Test("Pressure and temperature conversions round-trip accurately across TrackEngine and OverstintFormatters")
    func pressureAndTemperatureRoundTrips() {
        #expect(TrackEngine.convertPressureToBar(2.3, from: .bar) == 2.3)

        let psi = TrackEngine.convertPressureFromBar(2.1, to: .psi)
        #expect(abs(psi - (2.1 * TrackEngine.barToPsiFactor)) < 1e-9)
        let roundTrippedBar = TrackEngine.convertPressureToBar(psi, from: .psi)
        #expect(abs(roundTrippedBar - 2.1) < 1e-9)

        #expect(OverstintFormatters.convertTemperatureToCelsius(25, from: .celsius) == 25)
        let fahrenheit = OverstintFormatters.convertTemperatureFromCelsius(25, to: .fahrenheit)
        #expect(abs(fahrenheit - 77.0) < 1e-9)
        let roundTrippedCelsius = OverstintFormatters.convertTemperatureToCelsius(77.0, from: .fahrenheit)
        #expect(abs(roundTrippedCelsius - 25.0) < 1e-9)
    }

    @MainActor
    @Test("AppPreferences unit conversion helpers respect locale detection and manual overrides")
    func appPreferencesBidirectionalUnitConversions() {
        let suiteName = "overstint.tests.trackengine.\(UUID().uuidString)"
        defer {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let prefs = AppPreferences(defaultsSuiteName: suiteName)
        let itLocale = Locale(identifier: "it_IT")
        let usLocale = Locale(identifier: "en_US")

        // Auto-detection: it_IT -> bar/°C, en_US -> psi/°F
        #expect(abs(prefs.convertPressureFromBar(2.2, locale: itLocale) - 2.2) < 1e-9)
        #expect(abs(prefs.convertPressureToBar(2.2, locale: itLocale) - 2.2) < 1e-9)
        #expect(abs(prefs.convertTemperatureFromCelsius(25, locale: itLocale) - 25) < 1e-9)
        #expect(abs(prefs.convertTemperatureToCelsius(25, locale: itLocale) - 25) < 1e-9)

        let usPsi = prefs.convertPressureFromBar(2.0, locale: usLocale)
        #expect(abs(usPsi - 29.007547546) < 1e-6)
        #expect(abs(prefs.convertPressureToBar(usPsi, locale: usLocale) - 2.0) < 1e-9)
        #expect(abs(prefs.convertTemperatureFromCelsius(30, locale: usLocale) - 86.0) < 1e-9)
        #expect(abs(prefs.convertTemperatureToCelsius(86.0, locale: usLocale) - 30.0) < 1e-9)

        // Manual overrides take precedence over locale auto-detection
        prefs.pressureUnitOverride = .psi
        prefs.temperatureUnitOverride = .fahrenheit
        let overriddenPsi = prefs.convertPressureFromBar(2.1, locale: itLocale)
        #expect(abs(prefs.convertPressureToBar(overriddenPsi, locale: itLocale) - 2.1) < 1e-9)
        #expect(abs(prefs.convertTemperatureFromCelsius(25, locale: itLocale) - 77.0) < 1e-9)
        #expect(abs(prefs.convertTemperatureToCelsius(77.0, locale: itLocale) - 25.0) < 1e-9)

        prefs.pressureUnitOverride = .bar
        prefs.temperatureUnitOverride = .celsius
        #expect(abs(prefs.convertPressureFromBar(2.1, locale: usLocale) - 2.1) < 1e-9)
        #expect(abs(prefs.convertPressureToBar(2.1, locale: usLocale) - 2.1) < 1e-9)
        #expect(abs(prefs.convertTemperatureFromCelsius(25, locale: usLocale) - 25.0) < 1e-9)
        #expect(abs(prefs.convertTemperatureToCelsius(25.0, locale: usLocale) - 25.0) < 1e-9)
    }

    @Test("Formats lap times cleanly including minute-boundary carry-over and safe fallbacks")
    func formatLapTimeCases() {
        #expect(TrackEngine.formatLapTime(118.42) == "1:58.42")
        #expect(TrackEngine.formatLapTime(118.423, fractionalDigits: 3) == "1:58.423")
        #expect(TrackEngine.formatLapTime(58.05) == "0:58.05")
        #expect(TrackEngine.formatLapTime(59.999, fractionalDigits: 2) == "1:00.00")
        #expect(TrackEngine.formatLapTime(59.9995, fractionalDigits: 3) == "1:00.000")
        #expect(TrackEngine.formatLapTime(0) == "0:00.00")
        #expect(TrackEngine.formatLapTime(-4.5, fractionalDigits: 3) == "0:00.000")
        #expect(TrackEngine.formatLapTime(.nan) == "0:00.00")
        #expect(TrackEngine.formatLapTime(.infinity) == "0:00.00")
    }

    @Test("Parses valid lap time variants and rejects malformed or out-of-range inputs")
    func parseLapTimeCases() throws {
        let validSamples: [(String, Double)] = [
            ("1:58.42", 118.42),
            ("01:58.423", 118.423),
            ("1:58,42", 118.42),
            ("1'58.42", 118.42),
            ("1′58,42", 118.42),
            ("1’58.42", 118.42),
            ("58.42", 58.42),
            ("118.42", 118.42),
            ("58.42s", 58.42),
            ("58.42 s", 58.42),
            ("1:02:03.45", 3723.45)
        ]

        for (raw, expected) in validSamples {
            let parsed = try #require(TrackEngine.parseLapTime(raw))
            #expect(abs(parsed - expected) < 1e-6)
        }

        let invalidSamples = [
            "",
            "   ",
            "0",
            "0:00.00",
            "-5",
            "1:65.00",
            "1:60.00",
            "1:60:00",
            "1::58",
            ":58.42",
            "1:58:",
            "abc",
            "nan",
            "inf"
        ]

        for raw in invalidSamples {
            #expect(TrackEngine.parseLapTime(raw) == nil)
        }
    }

    @Test("Reverting heat cycles decrements only active unpaused tire components and clamps >= 0")
    @MainActor
    func revertHeatCycleFiltersAndClampsAtZero() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Panigale V4",
            type: .motorcycle,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            currentCounter: 15
        )
        context.insert(vehicle)

        let frontTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Slick",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 12,
            maxHeatCycles: 12,
            currentHeatCycles: 2
        )
        let customHeatTracked = MaintenanceComponent(
            vehicle: vehicle,
            name: "Warmers Set",
            category: .custom,
            triggerMode: .usageOnly,
            usageInterval: 15,
            maxHeatCycles: 15,
            currentHeatCycles: 1
        )
        let pausedTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rain Rear",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 10,
            isPaused: true,
            maxHeatCycles: 10,
            currentHeatCycles: 3
        )
        let inactiveTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Old Front",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 12,
            maxHeatCycles: 12,
            currentHeatCycles: 4,
            isActive: false
        )
        let brakePads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 20,
            currentHeatCycles: 2
        )
        vehicle.components = [frontTire, customHeatTracked, pausedTire, inactiveTire, brakePads]

        // Ignored when countedAsHeatCycle is false
        TrackEngine.revertHeatCycleIfNeeded(countedAsHeatCycle: false, from: vehicle.components)
        #expect(frontTire.currentHeatCycles == 2)
        #expect(customHeatTracked.currentHeatCycles == 1)

        // First revert decrements active unpaused tire / heat-cycle components only
        TrackEngine.revertHeatCycleIfNeeded(countedAsHeatCycle: true, from: vehicle.components)
        #expect(frontTire.currentHeatCycles == 1)
        #expect(customHeatTracked.currentHeatCycles == 0)
        #expect(pausedTire.currentHeatCycles == 3)
        #expect(inactiveTire.currentHeatCycles == 4)
        #expect(brakePads.currentHeatCycles == 2)

        // Additional reverts clamp cleanly at 0 (never negative)
        TrackEngine.revertHeatCycleIfNeeded(countedAsHeatCycle: true, from: vehicle.components)
        TrackEngine.revertHeatCycleIfNeeded(countedAsHeatCycle: true, from: vehicle.components)
        try context.save()

        #expect(frontTire.currentHeatCycles == 0)
        #expect(customHeatTracked.currentHeatCycles == 0)
    }

    @Test("Summarizes pure TrackDay inputs across circuits, costs, usage, and best laps")
    func summarizePureTrackDays() throws {
        let emptyDays: [TrackEngine.TrackDaySummaryInput] = []
        let emptyReport = TrackEngine.summarizeTrackDays(emptyDays)
        #expect(emptyReport.totalTrackDays == 0)
        #expect(emptyReport.totalSessions == 0)
        #expect(emptyReport.totalTrackUsage == 0)
        #expect(emptyReport.totalCost == 0)
        #expect(emptyReport.overallBestLapSeconds == nil)
        #expect(emptyReport.bestLapByCircuit.isEmpty)

        let mugelloDay1 = TrackEngine.TrackDaySummaryInput(
            circuitName: " Mugello ",
            trackUsageAmount: 145,
            registrationCost: 260,
            logisticsCost: 90,
            multiplierApplied: true,
            sessions: [
                TrackEngine.TrackSessionSummaryInput(sessionNumber: 1, manualBestLapSeconds: 121.50, countedAsHeatCycle: true),
                TrackEngine.TrackSessionSummaryInput(sessionNumber: 2, manualBestLapSeconds: 118.42, countedAsHeatCycle: true)
            ]
        )
        let mugelloDay2 = TrackEngine.TrackDaySummaryInput(
            circuitName: "mugello",
            trackUsageAmount: 110,
            registrationCost: 240,
            logisticsCost: 60,
            multiplierApplied: true,
            sessions: [
                TrackEngine.TrackSessionSummaryInput(sessionNumber: 1, manualBestLapSeconds: 117.85, countedAsHeatCycle: true),
                TrackEngine.TrackSessionSummaryInput(sessionNumber: 2, manualBestLapSeconds: nil, countedAsHeatCycle: false)
            ]
        )
        let misanoDay = TrackEngine.TrackDaySummaryInput(
            circuitName: "Misano",
            trackUsageAmount: 130,
            registrationCost: 220,
            logisticsCost: 80,
            multiplierApplied: false,
            sessions: [
                TrackEngine.TrackSessionSummaryInput(sessionNumber: 1, manualBestLapSeconds: 105.30, countedAsHeatCycle: true),
                TrackEngine.TrackSessionSummaryInput(sessionNumber: 2, manualBestLapSeconds: -1, countedAsHeatCycle: false)
            ]
        )

        let mugelloDay1Best = try #require(TrackEngine.bestLapSeconds(for: mugelloDay1))
        #expect(abs(mugelloDay1Best - 118.42) < 1e-9)

        let inputDays = [mugelloDay1, mugelloDay2, misanoDay]
        let report = TrackEngine.summarizeTrackDays(inputDays)

        #expect(report.totalTrackDays == 3)
        #expect(report.totalSessions == 6)
        #expect(abs(report.totalTrackUsage - 385.0) < 1e-9)
        #expect(abs(report.totalCost - 950.0) < 1e-9)

        let overallBest = try #require(report.overallBestLapSeconds)
        #expect(abs(overallBest - 105.30) < 1e-9)

        let mugelloBest = try #require(report.bestLap(forCircuit: "MUGELLO"))
        #expect(abs(mugelloBest - 117.85) < 1e-9)

        let misanoBest = try #require(report.bestLap(forCircuit: "Misano"))
        #expect(abs(misanoBest - 105.30) < 1e-9)
        #expect(report.bestLap(forCircuit: "Imola") == nil)
        #expect(report.bestLapByCircuit.count == 2)
    }

    @Test("SwiftData TrackDay adapters compute best lap and summary report")
    @MainActor
    func summarizeSwiftDataTrackDaysAdapter() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Daytona 675",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 8_500
        )
        context.insert(vehicle)

        let cremona = TrackDay(
            vehicle: vehicle,
            circuitName: "Cremona",
            trackUsageAmount: 120,
            registrationCost: 190,
            logisticsCost: 50,
            multiplierApplied: true
        )
        let session1 = TrackSession(trackDay: cremona, sessionNumber: 1, manualBestLapSeconds: 99.80, countedAsHeatCycle: true)
        let session2 = TrackSession(trackDay: cremona, sessionNumber: 2, manualBestLapSeconds: 97.45, countedAsHeatCycle: true)
        cremona.sessions = [session1, session2]
        vehicle.trackDays.append(cremona)
        try context.save()

        let dayBest = try #require(TrackEngine.bestLapSeconds(for: cremona))
        #expect(abs(dayBest - 97.45) < 1e-9)

        let trackDays: [TrackDay] = vehicle.trackDays
        let report = TrackEngine.summarizeTrackDays(trackDays)
        #expect(report.totalTrackDays == 1)
        #expect(report.totalSessions == 2)
        #expect(abs(report.totalTrackUsage - 120.0) < 1e-9)
        #expect(abs(report.totalCost - 240.0) < 1e-9)
        let summaryBest = try #require(report.overallBestLapSeconds)
        #expect(abs(summaryBest - 97.45) < 1e-9)
        let cremonaBest = try #require(report.bestLap(forCircuit: "cremona"))
        #expect(abs(cremonaBest - 97.45) < 1e-9)
    }

    @Test("Gearing comparison, Sag calculator, lap delta, and shareable setup text")
    func paddockProHelpers() throws {
        let gearing = try #require(
            TrackEngine.compareGearing(front: 15, rear: 45, baselineFront: 16, baselineRear: 43)
        )
        #expect(gearing.frontDelta == -1)
        #expect(gearing.rearDelta == 2)
        #expect(gearing.deltaPercent > 11.0 && gearing.deltaPercent < 12.0)

        let sag = try #require(
            TrackEngine.calculateSag(unloadedMm: 520, staticMm: 508, riderMm: 486)
        )
        #expect(abs(sag.staticSagMm - 12.0) < 1e-9)
        #expect(abs(sag.riderSagMm - 34.0) < 1e-9)

        #expect(TrackEngine.formatLapDelta(-0.42) == "-0.42s")
        #expect(TrackEngine.formatLapDelta(1.15) == "+1.15s")

        let shareText = TrackEngine.formatSetupShareText(
            vehicleName: "RCR",
            setupName: "Cremona Race",
            circuitName: "Cremona",
            snapshot: TrackEngine.SetupSnapshot(
                forkCompressionClicks: 8,
                targetHotFrontBar: 2.1,
                frontSprocketTeeth: 15,
                rearSprocketTeeth: 45
            ),
            baseline: TrackEngine.SetupSnapshot(
                forkCompressionClicks: 12,
                targetHotFrontBar: 2.3,
                frontSprocketTeeth: 16,
                rearSprocketTeeth: 43
            ),
            pressureUnit: .bar,
            language: .en
        )
        #expect(shareText.contains("RCR"))
        #expect(shareText.contains("Cremona"))
        #expect(shareText.contains("15/45"))
    }

    // MARK: - Usage from Laps and Minutes (Phase 3.1)

    @Test("Misano laps to km and miles")
    func misanoLapsToKmAndMiles() throws {
        let km = try #require(TrackEngine.computedTrackUsage(
            unit: .kilometers, lengthMeters: 4226, lapCounts: [8, 7, 9], durationMinutes: []
        ))
        #expect(abs(km - 101.424) < 1e-9)

        let miles = try #require(TrackEngine.computedTrackUsage(
            unit: .miles, lengthMeters: 4226, lapCounts: [8, 7, 9], durationMinutes: []
        ))
        #expect(abs(miles - 63.02195180147936) < 1e-9)

        let partial = try #require(TrackEngine.computedTrackUsage(
            unit: .kilometers, lengthMeters: 4226, lapCounts: [8, nil, -3], durationMinutes: []
        ))
        #expect(abs(partial - 33.808) < 1e-9)
    }

    @Test("Hours from minutes")
    func hoursFromMinutes() throws {
        let hours = try #require(TrackEngine.computedTrackUsage(
            unit: .hours, lengthMeters: 4226, lapCounts: [8, 7], durationMinutes: [20, 20, 25, nil]
        ))
        #expect(abs(hours - 1.0833333333333333) < 1e-9)

        let none = try #require(TrackEngine.computedTrackUsage(
            unit: .hours, lengthMeters: 4226, lapCounts: [8], durationMinutes: [nil, nil]
        ))
        #expect(none == 0)
        let noSessions = try #require(TrackEngine.computedTrackUsage(
            unit: .hours, lengthMeters: 4226, lapCounts: [8], durationMinutes: []
        ))
        #expect(noSessions == 0)
    }

    @Test("No computed usage")
    func noComputedUsage() throws {
        #expect(TrackEngine.computedTrackUsage(
            unit: .cycles, lengthMeters: 4226, lapCounts: [8], durationMinutes: [20]
        ) == nil)
        for length in [nil, 0, -1, Double.nan] as [Double?] {
            #expect(TrackEngine.computedTrackUsage(
                unit: .kilometers, lengthMeters: length, lapCounts: [8], durationMinutes: []
            ) == nil)
        }
        let zero = try #require(TrackEngine.computedTrackUsage(
            unit: .kilometers, lengthMeters: 4226, lapCounts: [], durationMinutes: []
        ))
        #expect(zero == 0)
    }

    @Test("Initial manual toggle (V-L1, Q4, legacy)")
    func initialManualToggle() {
        #expect(!TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: true, storedLengthMeters: nil, usageAmount: 50, lapCounts: [8, 7], durationMinutes: []
        ))
        #expect(TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: false, storedLengthMeters: nil, usageAmount: 80, lapCounts: [nil], durationMinutes: []
        ))
        #expect(TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: true, storedLengthMeters: nil, usageAmount: 50, lapCounts: [], durationMinutes: []
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: false, storedLengthMeters: nil, usageAmount: 0, lapCounts: [], durationMinutes: []
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .miles, storedOverride: true, storedLengthMeters: nil, usageAmount: 30, lapCounts: [5], durationMinutes: []
        ))
        #expect(TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: true, storedLengthMeters: 4226, usageAmount: 50, lapCounts: [8], durationMinutes: []
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: false, storedLengthMeters: 4226, usageAmount: 50, lapCounts: [], durationMinutes: []
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .kilometers, storedOverride: true, storedLengthMeters: 0, usageAmount: 50, lapCounts: [8], durationMinutes: []
        ))
        #expect(TrackEngine.initialManualUsage(
            unit: .hours, storedOverride: false, storedLengthMeters: nil, usageAmount: 3, lapCounts: [], durationMinutes: [nil]
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .hours, storedOverride: false, storedLengthMeters: nil, usageAmount: 0.5, lapCounts: [], durationMinutes: [20, 10]
        ))
        #expect(TrackEngine.initialManualUsage(
            unit: .hours, storedOverride: true, storedLengthMeters: nil, usageAmount: 0.5, lapCounts: [], durationMinutes: [20, 10]
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .hours, storedOverride: false, storedLengthMeters: nil, usageAmount: 0, lapCounts: [], durationMinutes: []
        ))
        #expect(!TrackEngine.initialManualUsage(
            unit: .cycles, storedOverride: false, storedLengthMeters: nil, usageAmount: 0, lapCounts: [], durationMinutes: []
        ))
        #expect(TrackEngine.initialManualUsage(
            unit: .cycles, storedOverride: false, storedLengthMeters: nil, usageAmount: 12, lapCounts: [], durationMinutes: []
        ))
    }

    @Test("Parsing laps and minutes")
    func parsingLapsAndMinutes() {
        let eight = TrackEngine.parseLapCount("8")
        #expect(eight.value == 8)
        #expect(eight.isValid)
        let empty = TrackEngine.parseLapCount("")
        #expect(empty.value == nil)
        #expect(empty.isValid)
        for text in ["201", "-1", "8.5", "abc"] {
            let invalid = TrackEngine.parseLapCount(text)
            #expect(invalid.value == nil)
            #expect(!invalid.isValid)
        }
        let zero = TrackEngine.parseSessionMinutes("0")
        #expect(zero.value == nil)
        #expect(!zero.isValid)
        let twenty = TrackEngine.parseSessionMinutes("20")
        #expect(twenty.value == 20)
        #expect(twenty.isValid)
        let tooLong = TrackEngine.parseSessionMinutes("601")
        #expect(tooLong.value == nil)
        #expect(!tooLong.isValid)
    }

    @MainActor
    @Test("Refresh writes usage, then apply adds wear")
    func refreshWritesUsageThenApplyAddsWear() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(
            name: "Panigale V2",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 12_000
        )
        context.insert(vehicle)
        let tyre = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rear Tyre",
            category: .tireSetSummer,
            triggerMode: .usageOnly,
            usageInterval: 5_000,
            lastResetCounter: 12_000,
            trackWearMultiplier: 6.0
        )
        vehicle.components = [tyre]
        let trackDay = TrackDay(vehicle: vehicle, circuitName: "Misano", circuitLengthMeters: 4226)
        vehicle.trackDays.append(trackDay)
        for laps in [8, 7, 9] {
            trackDay.sessions.append(TrackSession(trackDay: trackDay, lapCount: laps))
        }

        #expect(TrackEngine.refreshComputedTrackUsage(trackDay, unit: .kilometers))
        #expect(abs(trackDay.trackUsageAmount - 101.424) < 1e-9)

        TrackEngine.applyTrackDay(trackDay, to: vehicle)
        #expect(abs(vehicle.currentCounter - 12_101.424) < 1e-9)
        #expect(abs(tyre.trackWearBonusUsage - 507.12) < 1e-6)
    }

    @MainActor
    @Test("Track-only hour vehicle")
    func trackOnlyHourVehicle() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(
            name: "Kart",
            type: .motorcycle,
            trackUsageMode: .trackOnly,
            usageUnit: .hours,
            currentCounter: 120
        )
        context.insert(vehicle)
        let tyre = MaintenanceComponent(
            vehicle: vehicle,
            name: "Tyres",
            category: .tireSetSummer,
            triggerMode: .usageOnly,
            usageInterval: 50,
            lastResetCounter: 120,
            trackWearMultiplier: 1.0
        )
        vehicle.components = [tyre]
        let trackDay = TrackDay(vehicle: vehicle, circuitName: "Misano")
        vehicle.trackDays.append(trackDay)
        for minutes in [20, 20, 25] {
            trackDay.sessions.append(TrackSession(trackDay: trackDay, durationMinutes: minutes))
        }

        #expect(TrackEngine.refreshComputedTrackUsage(trackDay, unit: .hours))
        #expect(abs(trackDay.trackUsageAmount - 1.0833333333333333) < 1e-9)

        TrackEngine.applyTrackDay(trackDay, to: vehicle)
        #expect(abs(vehicle.currentCounter - 121.08333333333333) < 1e-9)
        #expect(tyre.trackWearBonusUsage == 0)
    }

    @MainActor
    @Test("Legacy hand-typed hours survive the first session with minutes")
    func legacyTypedHoursAreProtected() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Bike", type: .motorcycle, usageUnit: .hours, currentCounter: 100)
        context.insert(vehicle)
        let day = TrackDay(vehicle: vehicle, circuitName: "Misano", trackUsageAmount: 3)
        #expect(!day.usageManualOverride)

        #expect(TrackEngine.protectManualUsageBeforeSessionChange(day))
        day.sessions.append(TrackSession(trackDay: day, durationMinutes: 20))
        #expect(!TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(day.trackUsageAmount == 3)

        let fresh = TrackDay(vehicle: vehicle, circuitName: "Misano")
        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(fresh))
        #expect(!fresh.usageManualOverride)
    }

    @MainActor
    @Test("Manual mode and applied days are not refreshed")
    func manualAndAppliedDaysAreNotRefreshed() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Bike", type: .motorcycle, usageUnit: .kilometers, currentCounter: 1_000)
        context.insert(vehicle)

        let manual = TrackDay(
            vehicle: vehicle, circuitName: "Misano", trackUsageAmount: 50,
            circuitLengthMeters: 4226, usageManualOverride: true
        )
        manual.sessions.append(TrackSession(trackDay: manual, lapCount: 8))
        #expect(!TrackEngine.refreshComputedTrackUsage(manual, unit: .kilometers))
        #expect(manual.trackUsageAmount == 50)

        let applied = TrackDay(
            vehicle: vehicle, circuitName: "Misano", trackUsageAmount: 50,
            multiplierApplied: true, circuitLengthMeters: 4226
        )
        applied.sessions.append(TrackSession(trackDay: applied, lapCount: 12))
        #expect(!TrackEngine.refreshComputedTrackUsage(applied, unit: .kilometers))
        #expect(applied.trackUsageAmount == 50)
    }

    @MainActor
    @Test("Legacy day without length keeps its typed usage")
    func legacyDayWithoutLengthKeepsTypedUsage() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Bike", type: .motorcycle, usageUnit: .kilometers, currentCounter: 1_000)
        context.insert(vehicle)
        let day = TrackDay(vehicle: vehicle, circuitName: "Old Circuit", trackUsageAmount: 80)
        day.sessions.append(TrackSession(trackDay: day, lapCount: 10))
        #expect(!TrackEngine.refreshComputedTrackUsage(day, unit: .kilometers))
        #expect(day.trackUsageAmount == 80)
    }

    @MainActor
    @Test("Hour usage follows removed and re-entered minutes (V-M1)")
    func hourUsageFollowsRemovedMinutes() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Kart", type: .motorcycle, trackUsageMode: .trackOnly, usageUnit: .hours, currentCounter: 120)
        context.insert(vehicle)

        let day = TrackDay(vehicle: vehicle, circuitName: "Misano")
        vehicle.trackDays.append(day)
        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(day))
        let a = TrackSession(trackDay: day, durationMinutes: 20)
        day.sessions.append(a)
        #expect(TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(abs(day.trackUsageAmount - 0.3333333333333333) < 1e-9)

        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(day))
        day.sessions.removeAll { $0.id == a.id }
        context.delete(a)
        #expect(TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(day.trackUsageAmount == 0)

        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(day))
        #expect(!day.usageManualOverride)
        day.sessions.append(TrackSession(trackDay: day, durationMinutes: 25))
        #expect(TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(abs(day.trackUsageAmount - 0.4166666666666667) < 1e-9)

        let day2 = TrackDay(vehicle: vehicle, circuitName: "Misano")
        vehicle.trackDays.append(day2)
        let edited = TrackSession(trackDay: day2, durationMinutes: 20)
        day2.sessions.append(edited)
        #expect(TrackEngine.refreshComputedTrackUsage(day2, unit: .hours))
        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(day2))
        edited.durationMinutes = nil
        #expect(TrackEngine.refreshComputedTrackUsage(day2, unit: .hours))
        #expect(day2.trackUsageAmount == 0)
        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(day2))
        day2.sessions.append(TrackSession(trackDay: day2, durationMinutes: 25))
        #expect(TrackEngine.refreshComputedTrackUsage(day2, unit: .hours))
        #expect(abs(day2.trackUsageAmount - 0.4166666666666667) < 1e-9)
        #expect(!day2.usageManualOverride)
    }

    @MainActor
    @Test("Deleting the only timed session applies no stale hours (V-L2)")
    func deletingOnlyTimedSessionAppliesNoStaleHours() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Kart", type: .motorcycle, trackUsageMode: .trackOnly, usageUnit: .hours, currentCounter: 120)
        context.insert(vehicle)
        let day = TrackDay(vehicle: vehicle, circuitName: "Misano")
        vehicle.trackDays.append(day)
        let only = TrackSession(trackDay: day, durationMinutes: 30)
        day.sessions.append(only)
        #expect(TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(abs(day.trackUsageAmount - 0.5) < 1e-9)

        #expect(!TrackEngine.protectManualUsageBeforeSessionChange(day))
        day.sessions.removeAll { $0.id == only.id }
        context.delete(only)
        #expect(TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(day.trackUsageAmount == 0)

        TrackEngine.applyTrackDay(day, to: vehicle)
        #expect(vehicle.currentCounter == 120)
    }

    @MainActor
    @Test("Legacy hour day with sessions but no minutes stays protected")
    func legacyHourDayWithSessionsStaysProtected() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Bike", type: .motorcycle, usageUnit: .hours, currentCounter: 100)
        context.insert(vehicle)

        let day = TrackDay(vehicle: vehicle, circuitName: "Old Circuit", trackUsageAmount: 3)
        let first = TrackSession(trackDay: day)
        day.sessions.append(first)
        day.sessions.append(TrackSession(trackDay: day))
        #expect(TrackEngine.protectManualUsageBeforeSessionChange(day))
        day.sessions.removeAll { $0.id == first.id }
        context.delete(first)
        #expect(!TrackEngine.refreshComputedTrackUsage(day, unit: .hours))
        #expect(day.trackUsageAmount == 3)

        let day2 = TrackDay(vehicle: vehicle, circuitName: "Old Circuit", trackUsageAmount: 3)
        let session = TrackSession(trackDay: day2)
        day2.sessions.append(session)
        #expect(TrackEngine.protectManualUsageBeforeSessionChange(day2))
        session.durationMinutes = 20
        #expect(!TrackEngine.refreshComputedTrackUsage(day2, unit: .hours))
        #expect(day2.trackUsageAmount == 3)

        #expect(TrackEngine.initialManualUsage(
            unit: .hours, storedOverride: false, storedLengthMeters: nil, usageAmount: 3, lapCounts: [nil], durationMinutes: [nil]
        ))
    }
}
