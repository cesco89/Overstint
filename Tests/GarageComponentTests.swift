import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("GarageComponent")
struct GarageComponentTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day
        )
        return try #require(utcCalendar.date(from: components))
    }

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

    @MainActor
    @Test("ComponentHistoryHelper computes Last Cost Paid and chronological cost history per component")
    func componentHistoryLastCostPaidAndSorting() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let day1 = try Self.makeDate(year: 2026, month: 1, day: 10)
        let day2 = try Self.makeDate(year: 2026, month: 2, day: 1)
        let day3 = try Self.makeDate(year: 2026, month: 3, day: 15)
        let day4 = try Self.makeDate(year: 2026, month: 4, day: 1)
        let day5 = try Self.makeDate(year: 2026, month: 4, day: 10)

        let vehicle = Vehicle(
            name: "RS 660",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 16_500
        )
        context.insert(vehicle)

        let frontPads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 15_000,
            lastResetDate: day3
        )
        let oilService = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil Service",
            category: .serviceTagliando,
            triggerMode: .bothFirstWins,
            usageInterval: 10_000,
            timeIntervalMonths: 12,
            lastResetCounter: 16_500,
            lastResetDate: day5
        )
        let chainDrive = MaintenanceComponent(
            vehicle: vehicle,
            name: "Chain & Sprockets",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 0,
            lastResetDate: day1
        )
        context.insert(frontPads)
        context.insert(oilService)
        context.insert(chainDrive)

        let initialService = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Annual Service & Pads",
            date: day1,
            counterAtService: 10_000,
            performedBy: .workshop,
            workshopName: "Officina Moto",
            partsCost: 120,
            laborCost: 80,
            resetComponentIDs: [frontPads.id, oilService.id]
        )
        let sameDayLowCounter = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Morning Pad Inspection & Swap",
            date: day2,
            counterAtService: 12_000,
            performedBy: .diy,
            partsCost: 50,
            laborCost: 0,
            resetComponentIDs: [frontPads.id]
        )
        let sameDayHighCounter = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Evening Pad Replacement",
            date: day2,
            counterAtService: 12_500,
            performedBy: .diy,
            partsCost: 75,
            laborCost: 0,
            resetComponentIDs: [frontPads.id]
        )
        let newerPadService = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Track Sintered Front Pads",
            date: day3,
            counterAtService: 15_000,
            performedBy: .workshop,
            workshopName: "Paddock Tech",
            partsCost: 165,
            laborCost: 45,
            resetComponentIDs: [frontPads.id]
        )
        let unrelatedRepair = ServiceLog(
            vehicle: vehicle,
            category: .unexpectedRepair,
            title: "Water Pump Seal Repair",
            date: day4,
            counterAtService: 16_000,
            performedBy: .authorizedDealer,
            partsCost: 300,
            laborCost: 150,
            resetComponentIDs: []
        )
        let warrantyOilClaim = ServiceLog(
            vehicle: vehicle,
            category: .warranty,
            title: "Oil Cooler Recall & Oil Fill",
            date: day5,
            counterAtService: 16_500,
            performedBy: .authorizedDealer,
            resetComponentIDs: [oilService.id],
            warrantyType: .officialRecall,
            claimNumber: "RC-2026-09",
            coveredValueEstimate: 240
        )

        context.insert(initialService)
        context.insert(sameDayLowCounter)
        context.insert(sameDayHighCounter)
        context.insert(newerPadService)
        context.insert(unrelatedRepair)
        context.insert(warrantyOilClaim)
        try context.save()

        let padLastPaid = try #require(
            ComponentHistoryHelper.lastCostPaid(for: frontPads.id, from: vehicle.serviceLogs)
        )
        #expect(padLastPaid.id == newerPadService.id)
        #expect(padLastPaid.totalCost == 210)
        #expect(padLastPaid.title == "Track Sintered Front Pads")

        let padHistory = ComponentHistoryHelper.costHistory(for: frontPads.id, from: vehicle.serviceLogs)
        #expect(padHistory.map(\.id) == [
            newerPadService.id,
            sameDayHighCounter.id,
            sameDayLowCounter.id,
            initialService.id
        ])

        let oilLastPaid = try #require(
            ComponentHistoryHelper.lastCostPaid(for: oilService.id, from: vehicle.serviceLogs)
        )
        #expect(oilLastPaid.id == warrantyOilClaim.id)
        #expect(oilLastPaid.totalCost == 0)
        #expect(oilLastPaid.category == .warranty)

        let oilHistory = ComponentHistoryHelper.costHistory(for: oilService.id, from: vehicle.serviceLogs)
        #expect(oilHistory.map(\.id) == [warrantyOilClaim.id, initialService.id])

        #expect(ComponentHistoryHelper.lastCostPaid(for: chainDrive.id, from: vehicle.serviceLogs) == nil)
        #expect(ComponentHistoryHelper.costHistory(for: chainDrive.id, from: vehicle.serviceLogs).isEmpty)

        // Verify deterministic UUID tie-breaker on pure value snapshots when date and counter are identical.
        let lowUUID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let highUUID = try #require(UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"))
        let tieEntries = [
            ComponentCostHistoryEntry(
                id: lowUUID,
                date: day1,
                counterAtService: 10_000,
                title: "First",
                category: .ordinary,
                totalCost: 100,
                resetComponentIDs: [chainDrive.id]
            ),
            ComponentCostHistoryEntry(
                id: highUUID,
                date: day1,
                counterAtService: 10_000,
                title: "Second",
                category: .ordinary,
                totalCost: 120,
                resetComponentIDs: [chainDrive.id]
            )
        ]
        let sortedTie = ComponentHistoryHelper.costHistory(for: chainDrive.id, from: tieEntries)
        #expect(sortedTie.map(\.id) == [highUUID, lowUUID])
        #expect(ComponentHistoryHelper.lastCostPaid(for: chainDrive.id, from: tieEntries)?.id == highUUID)
    }

    @MainActor
    @Test("SeasonalStorageHelper toggles storage idempotently and integrates with ProjectionEngine")
    func seasonalStorageRoundtripWithProjectionEngine() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let day0 = try Self.makeDate(year: 2026, month: 1, day: 1)
        let storageStart = try Self.makeDate(year: 2026, month: 1, day: 11)
        let storageMid = try Self.makeDate(year: 2026, month: 1, day: 21)
        let storageEnd = try Self.makeDate(year: 2026, month: 1, day: 31)
        let day40 = try Self.makeDate(year: 2026, month: 2, day: 10)
        let expectedDue = try Self.makeDate(year: 2026, month: 3, day: 12)

        let vehicle = Vehicle(
            name: "Winter Coupe",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 10_000
        )
        context.insert(vehicle)

        let oilService = MaintenanceComponent(
            vehicle: vehicle,
            name: "Oil Service",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 5_000,
            lastResetCounter: 10_000,
            lastResetDate: day0
        )
        context.insert(oilService)

        let log1 = OdometerLog(vehicle: vehicle, value: 10_000, recordedAt: day0, source: .manual)
        let log2 = OdometerLog(vehicle: vehicle, value: 12_000, recordedAt: day40, source: .manual)
        context.insert(log1)
        context.insert(log2)
        vehicle.currentCounter = 12_000
        try context.save()

        #expect(SeasonalStorageHelper.activeStorageDurationDays(for: vehicle, referenceDate: storageMid, calendar: Self.utcCalendar) == nil)

        SeasonalStorageHelper.enterStorage(vehicle: vehicle, at: storageStart)
        #expect(vehicle.isInSeasonalStorage)
        #expect(vehicle.seasonalStorageStartedAt == storageStart)
        #expect(vehicle.seasonalStorageIntervals.count == 1)
        #expect(vehicle.seasonalStorageIntervals.first?.endDate == nil)

        // Idempotent second call must not overwrite startDate or append a duplicate open interval.
        SeasonalStorageHelper.enterStorage(vehicle: vehicle, at: storageMid)
        #expect(vehicle.seasonalStorageStartedAt == storageStart)
        #expect(vehicle.seasonalStorageIntervals.count == 1)
        #expect(
            SeasonalStorageHelper.activeStorageDurationDays(
                for: vehicle,
                referenceDate: storageMid,
                calendar: Self.utcCalendar
            ) == 10
        )

        let storedProjection = ProjectionEngine.project(
            vehicle: vehicle,
            component: oilService,
            referenceDate: day40,
            calendar: Self.utcCalendar
        )
        #expect(storedProjection.usageEstimatedDueDate == nil)

        SeasonalStorageHelper.exitStorage(vehicle: vehicle, at: storageEnd)
        try context.save()

        #expect(!vehicle.isInSeasonalStorage)
        #expect(vehicle.seasonalStorageStartedAt == nil)
        #expect(vehicle.seasonalStorageIntervals.count == 1)
        #expect(vehicle.seasonalStorageIntervals.first?.startDate == storageStart)
        #expect(vehicle.seasonalStorageIntervals.first?.endDate == storageEnd)
        #expect(SeasonalStorageHelper.activeStorageDurationDays(for: vehicle, referenceDate: day40, calendar: Self.utcCalendar) == nil)

        // Repeated exit is a safe no-op.
        SeasonalStorageHelper.exitStorage(vehicle: vehicle, at: day40)
        #expect(vehicle.seasonalStorageIntervals.count == 1)

        // 40-day window minus 20 storage days = 20 active days -> +2,000 km / 20 = 100 km/day -> 3,000 km left = 30 days.
        let resumedProjection = ProjectionEngine.project(
            vehicle: vehicle,
            component: oilService,
            referenceDate: day40,
            calendar: Self.utcCalendar
        )
        #expect(resumedProjection.activeDaysInWindow == 20)
        #expect(resumedProjection.dailyVelocity == 100)
        #expect(resumedProjection.hasReliableVelocity)
        #expect(resumedProjection.usageEstimatedDueDate == expectedDue)

        // Verify toggleStorage roundtrip.
        SeasonalStorageHelper.toggleStorage(vehicle: vehicle, at: day40)
        #expect(vehicle.isInSeasonalStorage)
        #expect(vehicle.seasonalStorageIntervals.count == 2)
        SeasonalStorageHelper.toggleStorage(vehicle: vehicle, at: expectedDue)
        #expect(!vehicle.isInSeasonalStorage)
        #expect(vehicle.seasonalStorageIntervals.last?.endDate == expectedDue)
    }

    @MainActor
    @Test("VehicleUsageModeHelper provisions Road Baseline and checklists once without duplication")
    func usageModeSwitchingWithoutDuplication() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let refDate = try Self.makeDate(year: 2026, month: 5, day: 1)

        let vehicle = Vehicle(
            name: "GR Yaris",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 8_500
        )
        context.insert(vehicle)
        try context.save()

        #expect(vehicle.setups.isEmpty)
        #expect(vehicle.checklists.isEmpty)
        #expect(vehicle.activeSetupID == nil)

        VehicleUsageModeHelper.updateUsageMode(
            vehicle: vehicle,
            to: .mixedRoadAndTrack,
            language: .en,
            referenceDate: refDate
        )
        try context.save()

        #expect(vehicle.trackUsageMode == .mixedRoadAndTrack)
        #expect(vehicle.setups.count == 1)
        let baseline = try #require(vehicle.setups.first)
        #expect(baseline.isRoadBaseline)
        #expect(vehicle.activeSetupID == baseline.id)
        #expect(vehicle.checklists.count == 2)
        #expect(Set(vehicle.checklists.map(\.phase)) == Set([.preTrack, .postTrack]))
        #expect(vehicle.checklists.allSatisfy { !$0.items.isEmpty })

        // Switching to trackOnly must not duplicate existing setup or checklists.
        VehicleUsageModeHelper.updateUsageMode(
            vehicle: vehicle,
            to: .trackOnly,
            language: .en,
            referenceDate: refDate
        )
        try context.save()

        #expect(vehicle.trackUsageMode == .trackOnly)
        #expect(vehicle.setups.count == 1)
        #expect(vehicle.activeSetupID == baseline.id)
        #expect(vehicle.checklists.count == 2)

        // Switching back to roadOnly preserves user data cleanly.
        VehicleUsageModeHelper.updateUsageMode(
            vehicle: vehicle,
            to: .roadOnly,
            language: .en,
            referenceDate: refDate
        )
        #expect(vehicle.trackUsageMode == .roadOnly)
        #expect(vehicle.setups.count == 1)
        #expect(vehicle.checklists.count == 2)
    }

    @Test("All new UI enums resolve non-empty en and it localization keys and silhouette defaults")
    func enumLocalizationAndSilhouetteSuggestions() {
        let allKeys: [String] =
            VehicleVisualStyle.allCases.map(\.localizationKey)
            + SilhouetteCategory.allCases.map(\.localizationKey)
            + TriggerMode.allCases.map(\.localizationKey)
            + TireWearSide.allCases.map(\.localizationKey)
            + PerformerType.allCases.map(\.localizationKey)

        #expect(allKeys.count == 22)

        for key in allKeys {
            let enValue = L10n.string(key, language: .en, bundle: .main)
            let itValue = L10n.string(key, language: .it, bundle: .main)

            #expect(!enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!itValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(enValue != key)
            #expect(itValue != key)
        }

        #expect(SilhouetteCategory.defaultCategory(for: .car) == .sedan)
        #expect(SilhouetteCategory.defaultCategory(for: .motorcycle) == .nakedMoto)
        #expect(SilhouetteCategory.defaultCategory(for: .scooter) == .scooter)
        #expect(SilhouetteCategory.defaultCategory(for: .other) == .generic)

        for vehicleType in VehicleType.allCases {
            let suggested = SilhouetteCategory.suggestedCategories(for: vehicleType)
            #expect(!suggested.isEmpty)
            #expect(suggested.first == SilhouetteCategory.defaultCategory(for: vehicleType))
        }
        #expect(SilhouetteCategory.allCases.count == 10)
    }

    @Test("Replacement snapshot follows the component index")
    func replacementSnapshotFollowsComponentIndex() {
        let first = UUID()
        let second = UUID()
        let snapshot = ComponentHistoryHelper.replacementSnapshot(
            for: second,
            resetComponentIDs: [first, second],
            usages: [12_000, 300],
            wearFractions: [0.8, 0.05]
        )
        #expect(snapshot?.usage == 300)
        #expect(snapshot?.wear == 0.05)

        #expect(ComponentHistoryHelper.replacementSnapshot(
            for: second,
            resetComponentIDs: [first, second],
            usages: [12_000],
            wearFractions: [0.8, 0.05]
        ) == nil)
        #expect(ComponentHistoryHelper.replacementSnapshot(
            for: UUID(),
            resetComponentIDs: [first, second],
            usages: [12_000, 300],
            wearFractions: [0.8, 0.05]
        ) == nil)
        #expect(ComponentHistoryHelper.replacementSnapshot(
            for: first,
            resetComponentIDs: [first, second],
            usages: [.nan, 300],
            wearFractions: [0.8, 0.05]
        ) == nil)
        let clamped = ComponentHistoryHelper.replacementSnapshot(
            for: first,
            resetComponentIDs: [first],
            usages: [-5],
            wearFractions: [0.2]
        )
        #expect(clamped?.usage == 0)
    }

    @Test("Older records derive distance from the previous replacement")
    func olderRecordsDeriveDistance() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        func entry(counter: Double, usage: Double? = nil, wear: Double? = nil) -> ComponentCostHistoryEntry {
            ComponentCostHistoryEntry(
                date: date,
                counterAtService: counter,
                title: "Service",
                category: .ordinary,
                totalCost: 0,
                usageAtReplacement: usage,
                wearAtReplacement: wear
            )
        }

        let filled = ComponentHistoryHelper.fillingMissingReplacementUsage([
            entry(counter: 41_000),
            entry(counter: 30_000),
            entry(counter: 12_000, usage: 12_000, wear: 0.8)
        ])
        #expect(filled.map(\.usageAtReplacement) == [11_000, 18_000, 12_000])
        #expect(filled.map(\.wearAtReplacement) == [nil, nil, 0.8])

        let backdated = ComponentHistoryHelper.fillingMissingReplacementUsage([
            entry(counter: 9_000),
            entry(counter: 12_000, usage: 12_000, wear: 0.8)
        ])
        #expect(backdated[0].usageAtReplacement == nil)

        let single = ComponentHistoryHelper.fillingMissingReplacementUsage([entry(counter: 5_000)])
        #expect(single[0].usageAtReplacement == nil)
    }
}
