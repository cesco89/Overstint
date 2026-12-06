import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("ServiceLogEngine")
struct ServiceLogEngineTests {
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
    @Test("Ordinary service creation batch-resets selected components via WearEngine and updates Last Cost Paid")
    func ordinaryServiceBatchResetsAndLastCostPaid() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let oldDate = try Self.makeDate(year: 2025, month: 6, day: 1)
        let serviceDate = try Self.makeDate(year: 2026, month: 5, day: 12)

        let vehicle = Vehicle(
            name: "Panigale V2",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 12_000
        )
        context.insert(vehicle)

        let oilService = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil & Filter",
            category: .serviceTagliando,
            triggerMode: .bothFirstWins,
            usageInterval: 10_000,
            timeIntervalMonths: 12,
            lastResetCounter: 6_000,
            lastResetDate: oldDate,
            accumulatedUsageBeforePause: 450,
            trackWearBonusUsage: 1_250,
            currentHeatCycles: 4
        )
        let frontTires = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Slick Tire",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 3_000,
            lastResetCounter: 8_500,
            lastResetDate: oldDate,
            accumulatedUsageBeforePause: 200,
            trackWearBonusUsage: 800,
            maxHeatCycles: 12,
            currentHeatCycles: 9
        )
        let chainDrive = MaintenanceComponent(
            vehicle: vehicle,
            name: "Chain & Sprockets",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 4_000,
            lastResetDate: oldDate,
            accumulatedUsageBeforePause: 150,
            trackWearBonusUsage: 600,
            currentHeatCycles: 2
        )

        context.insert(oilService)
        context.insert(frontTires)
        context.insert(chainDrive)
        vehicle.components = [oilService, frontTires, chainDrive]

        let foreignComponentID = UUID()
        let draft = ServiceLogDraft(
            category: .ordinary,
            title: "  Annual Service & Front Tire Swap  ",
            date: serviceDate,
            counterAtService: 12_000,
            performedBy: .workshop,
            workshopName: "  Desmo Garage  ",
            partsCost: 240,
            laborCost: 110,
            resetComponentIDs: [oilService.id, frontTires.id, oilService.id, foreignComponentID],
            symptomDescription: "Ignored on ordinary",
            downtimeDays: 3,
            warrantyType: .extended,
            claimNumber: "IGNORED-1",
            coveredValueEstimate: 999,
            notes: "  Motul 300V + Pirelli SC1  "
        )

        let result = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        #expect(result.serviceLog.category == .ordinary)
        #expect(result.serviceLog.title == "Annual Service & Front Tire Swap")
        #expect(result.serviceLog.workshopName == "Desmo Garage")
        #expect(result.serviceLog.notes == "Motul 300V + Pirelli SC1")
        #expect(result.serviceLog.totalCost == 350)
        #expect(result.serviceLog.resetComponentIDs == [oilService.id, frontTires.id])
        #expect(result.serviceLog.symptomDescription == nil)
        #expect(result.serviceLog.downtimeDays == nil)
        #expect(result.serviceLog.warrantyType == nil)
        #expect(result.serviceLog.claimNumber == nil)
        #expect(result.serviceLog.coveredValueEstimate == nil)
        #expect(result.resetComponents.map(\.id) == [oilService.id, frontTires.id])
        #expect(vehicle.serviceLogs.count == 1)

        // Selected components were reset via WearEngine.reset(...)
        for resetComponent in [oilService, frontTires] {
            #expect(resetComponent.lastResetCounter == 12_000)
            #expect(resetComponent.lastResetDate == serviceDate)
            #expect(resetComponent.accumulatedUsageBeforePause == 0)
            #expect(resetComponent.trackWearBonusUsage == 0)
            #expect(resetComponent.currentHeatCycles == 0)
        }

        // Unselected component stays completely untouched
        #expect(chainDrive.lastResetCounter == 4_000)
        #expect(chainDrive.lastResetDate == oldDate)
        #expect(chainDrive.accumulatedUsageBeforePause == 150)
        #expect(chainDrive.trackWearBonusUsage == 600)
        #expect(chainDrive.currentHeatCycles == 2)

        // ComponentHistoryHelper immediately surfaces Last Cost Paid for reset components
        let oilLastPaid = try #require(
            ComponentHistoryHelper.lastCostPaid(for: oilService.id, from: vehicle.serviceLogs)
        )
        #expect(oilLastPaid.id == result.serviceLog.id)
        #expect(oilLastPaid.totalCost == 350)

        let tireLastPaid = try #require(
            ComponentHistoryHelper.lastCostPaid(for: frontTires.id, from: vehicle.serviceLogs)
        )
        #expect(tireLastPaid.id == result.serviceLog.id)
        #expect(tireLastPaid.totalCost == 350)

        #expect(ComponentHistoryHelper.lastCostPaid(for: chainDrive.id, from: vehicle.serviceLogs) == nil)
    }

    @MainActor
    @Test("Odometer sync updates vehicle counter and logs .serviceLog only when counterAtService exceeds currentCounter")
    func odometerSyncRuleOnServiceCreation() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let date1 = try Self.makeDate(year: 2026, month: 2, day: 1)
        let date2 = try Self.makeDate(year: 2026, month: 3, day: 1)
        let date3 = try Self.makeDate(year: 2026, month: 4, day: 1)

        let vehicle = Vehicle(
            name: "GR Yaris",
            type: .car,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 20_000
        )
        context.insert(vehicle)

        // Backdated historical service (< currentCounter): never lowers counter or creates OdometerLog
        let backdatedResult = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "Historical Differential Oil",
                date: date1,
                counterAtService: 18_500,
                partsCost: 85,
                laborCost: 40
            ),
            for: vehicle,
            in: context
        )
        #expect(vehicle.currentCounter == 20_000)
        #expect(backdatedResult.insertedOdometerLog == nil)
        #expect(vehicle.odometerLogs.isEmpty)

        // Equal counter (== currentCounter): does not create redundant OdometerLog
        let equalResult = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "20k Inspection",
                date: date2,
                counterAtService: 20_000,
                partsCost: 60,
                laborCost: 60
            ),
            for: vehicle,
            in: context
        )
        #expect(vehicle.currentCounter == 20_000)
        #expect(equalResult.insertedOdometerLog == nil)
        #expect(vehicle.odometerLogs.isEmpty)

        // Forward counter (> currentCounter): updates currentCounter and inserts OdometerLog(source: .serviceLog)
        let forwardResult = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "21k Major Service",
                date: date3,
                counterAtService: 21_250,
                partsCost: 190,
                laborCost: 140
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(vehicle.currentCounter == 21_250)
        let odometerLog = try #require(forwardResult.insertedOdometerLog)
        #expect(odometerLog.value == 21_250)
        #expect(odometerLog.recordedAt == date3)
        #expect(odometerLog.source == .serviceLog)
        #expect(odometerLog.note == "21k Major Service")
        #expect(odometerLog.vehicle?.id == vehicle.id)
        #expect(vehicle.odometerLogs.count == 1)

        let persistedOdometerLogs = try context.fetch(FetchDescriptor<OdometerLog>())
        #expect(persistedOdometerLogs.count == 1)
    }

    @MainActor
    @Test("Unexpected repair detects active warranties, rejects date/counter-expired warranties, and persists symptom fields")
    func unexpectedRepairWarrantyDetectionAndPersistence() throws {
        let checkDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let manufacturerExpiry = try Self.makeDate(year: 2027, month: 6, day: 30)
        let extendedExpiry = try Self.makeDate(year: 2028, month: 12, day: 31)
        let afterAllExpiries = try Self.makeDate(year: 2029, month: 1, day: 1)

        // Pure snapshot helper ignores non-warranty deadlines
        let nonWarrantySnapshots: [(id: UUID, kind: DeadlineKind, title: String, expiryDate: Date, counterLimit: Double?)] = [
            (UUID(), .revisione, "Inspection", extendedExpiry, nil),
            (UUID(), .assicurazione, "Insurance", extendedExpiry, nil),
            (UUID(), .bollo, "Road Tax", extendedExpiry, nil),
            (UUID(), .custom, "Custom", extendedExpiry, nil)
        ]
        #expect(
            ServiceLogEngine.activeWarrantyCoverages(
                from: nonWarrantySnapshots,
                currentCounter: 45_000,
                referenceDate: checkDate,
                calendar: Self.utcCalendar
            ).isEmpty
        )

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "RS 660",
            type: .motorcycle,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 45_000
        )
        context.insert(vehicle)

        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 40_000,
            lastResetDate: checkDate
        )
        context.insert(component)

        let inspection = DocumentDeadline(
            vehicle: vehicle,
            kind: .revisione,
            title: "Inspection",
            expiryDate: extendedExpiry
        )
        let manufacturerWarranty = DocumentDeadline(
            vehicle: vehicle,
            kind: .warrantyManufacturer,
            title: "Factory Warranty",
            expiryDate: manufacturerExpiry,
            counterLimit: 100_000
        )
        let extendedWarranty = DocumentDeadline(
            vehicle: vehicle,
            kind: .warrantyExtended,
            title: "Extended Warranty",
            expiryDate: extendedExpiry,
            counterLimit: 120_000
        )
        context.insert(inspection)
        context.insert(manufacturerWarranty)
        context.insert(extendedWarranty)
        vehicle.components = [component]
        vehicle.deadlines = [inspection, manufacturerWarranty, extendedWarranty]

        // Both manufacturer & extended warranties active at 45,000 km on 2026-06-15
        let activeAt45k = ServiceLogEngine.activeWarrantyCoverages(
            for: vehicle,
            at: checkDate,
            counter: 45_000,
            calendar: Self.utcCalendar
        )
        #expect(activeAt45k.count == 2)
        #expect(activeAt45k[0].id == manufacturerWarranty.id)
        #expect(activeAt45k[0].kind == .warrantyManufacturer)
        #expect(activeAt45k[0].usageRemaining == 55_000)
        #expect((activeAt45k[0].daysRemaining ?? 0) > 365)
        #expect(activeAt45k[1].id == extendedWarranty.id)
        #expect(activeAt45k[1].usageRemaining == 75_000)

        // At 110,000 km, manufacturer (>100k) is excluded while extended (<=120k) remains active
        let activeAt110k = ServiceLogEngine.activeWarrantyCoverages(
            for: vehicle,
            at: checkDate,
            counter: 110_000,
            calendar: Self.utcCalendar
        )
        #expect(activeAt110k.map(\.id) == [extendedWarranty.id])
        #expect(activeAt110k[0].usageRemaining == 10_000)

        // Expired by counterAtService > counterLimit -> empty coverage
        #expect(
            ServiceLogEngine.activeWarrantyCoverages(
                for: vehicle,
                at: checkDate,
                counter: 120_001,
                calendar: Self.utcCalendar
            ).isEmpty
        )

        // Expired by date -> empty coverage
        #expect(
            ServiceLogEngine.activeWarrantyCoverages(
                for: vehicle,
                at: afterAllExpiries,
                counter: 45_000,
                calendar: Self.utcCalendar
            ).isEmpty
        )

        let repairResult = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .unexpectedRepair,
                title: "Thermostat Housing Replacement",
                date: checkDate,
                counterAtService: 45_200,
                performedBy: .workshop,
                workshopName: "Officina Centrale",
                partsCost: 145,
                laborCost: 120,
                checkedComponentIDs: [component.id],
                symptomDescription: "  Coolant seep near thermostat flange  ",
                downtimeDays: 3,
                warrantyType: .legalManufacturer,
                claimNumber: "SHOULD-BE-CLEARED",
                coveredValueEstimate: 300
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(repairResult.serviceLog.category == .unexpectedRepair)
        #expect(repairResult.serviceLog.symptomDescription == "Coolant seep near thermostat flange")
        #expect(repairResult.serviceLog.downtimeDays == 3)
        #expect(repairResult.serviceLog.totalCost == 265)
        #expect(repairResult.serviceLog.resetComponentIDs.isEmpty)
        #expect(repairResult.resetComponents.isEmpty)
        #expect(repairResult.serviceLog.warrantyType == nil)
        #expect(repairResult.serviceLog.claimNumber == nil)
        #expect(repairResult.serviceLog.coveredValueEstimate == nil)
        #expect(component.lastResetCounter == 40_000)
        #expect(vehicle.currentCounter == 45_200)
    }

    @MainActor
    @Test("Warranty claim creation defaults out-of-pocket total to zero and honors explicit deductible overrides")
    func warrantyClaimCreationAndCostResolution() throws {
        // Pure cost resolution behavior across categories and edge inputs
        #expect(
            ServiceLogEngine.resolveTotalCost(
                category: .warranty,
                partsCost: 0,
                laborCost: 0,
                totalCostOverride: nil
            ) == 0.0
        )
        #expect(
            ServiceLogEngine.resolveTotalCost(
                category: .warranty,
                partsCost: 420,
                laborCost: 180,
                totalCostOverride: nil
            ) == 0.0
        )
        #expect(
            ServiceLogEngine.resolveTotalCost(
                category: .warranty,
                partsCost: 420,
                laborCost: 180,
                totalCostOverride: 50
            ) == 50.0
        )
        #expect(
            ServiceLogEngine.resolveTotalCost(
                category: .ordinary,
                partsCost: -25,
                laborCost: 75,
                totalCostOverride: nil
            ) == 75.0
        )
        #expect(
            ServiceLogEngine.resolveTotalCost(
                category: .unexpectedRepair,
                partsCost: 100,
                laborCost: 50,
                totalCostOverride: -15
            ) == 0.0
        )

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let claimDate = try Self.makeDate(year: 2026, month: 7, day: 10)

        let vehicle = Vehicle(
            name: "Giulia QV",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 32_000
        )
        context.insert(vehicle)

        let zeroOutOfPocket = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .warranty,
                title: "Alternator Replacement Under Warranty",
                date: claimDate,
                counterAtService: 32_000,
                performedBy: .authorizedDealer,
                workshopName: "Alfa Official Service",
                partsCost: 650,
                laborCost: 220,
                totalCostOverride: nil,
                warrantyType: .extended,
                claimNumber: "  CLM-2026-77  ",
                coveredValueEstimate: 870
            ),
            for: vehicle,
            in: context
        )

        let deductibleClaim = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .warranty,
                title: "Recall Firmware & Harness",
                date: claimDate,
                counterAtService: 32_000,
                performedBy: .authorizedDealer,
                partsCost: 180,
                laborCost: 90,
                totalCostOverride: 75,
                warrantyType: .officialRecall,
                claimNumber: "RCL-991",
                coveredValueEstimate: 270
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(zeroOutOfPocket.serviceLog.totalCost == 0.0)
        #expect(zeroOutOfPocket.serviceLog.warrantyType == .extended)
        #expect(zeroOutOfPocket.serviceLog.claimNumber == "CLM-2026-77")
        #expect(zeroOutOfPocket.serviceLog.coveredValueEstimate == 870)
        #expect(zeroOutOfPocket.serviceLog.resetComponentIDs.isEmpty)
        #expect(zeroOutOfPocket.serviceLog.symptomDescription == nil)
        #expect(zeroOutOfPocket.serviceLog.downtimeDays == nil)

        #expect(deductibleClaim.serviceLog.totalCost == 75)
        #expect(deductibleClaim.serviceLog.warrantyType == .officialRecall)
        #expect(deductibleClaim.serviceLog.claimNumber == "RCL-991")
        #expect(deductibleClaim.serviceLog.coveredValueEstimate == 270)
    }

    @MainActor
    @Test("MediaAttachment linking and deleteServiceLog cascade cleanly and return deduplicated cleanup paths")
    func mediaAttachmentLinkingAndServiceLogDeletion() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let date1 = try Self.makeDate(year: 2026, month: 4, day: 1)
        let date2 = try Self.makeDate(year: 2026, month: 4, day: 15)

        let vehicle = Vehicle(
            name: "Street Triple RS",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 14_000
        )
        context.insert(vehicle)

        let vehicleHeroAttachment = MediaAttachment(
            relativePath: "vehicles/hero.png",
            createdAt: date1,
            vehicle: vehicle
        )
        context.insert(vehicleHeroAttachment)
        if !vehicle.attachments.contains(where: { $0.id == vehicleHeroAttachment.id }) {
            vehicle.attachments.append(vehicleHeroAttachment)
        }

        let targetResult = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "Spring Service",
                date: date1,
                counterAtService: 14_000,
                partsCost: 110,
                laborCost: 70,
                attachmentPaths: [
                    "  services/invoice-1.jpg  ",
                    "",
                    "   ",
                    "services/photo-2.png",
                    "services/invoice-1.jpg"
                ]
            ),
            for: vehicle,
            in: context
        )

        let siblingResult = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .unexpectedRepair,
                title: "Fork Seal Repair",
                date: date2,
                counterAtService: 14_300,
                partsCost: 45,
                laborCost: 90,
                symptomDescription: "Left fork stanchion misting",
                attachmentPaths: ["services/sibling.jpg"]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        let targetLog = targetResult.serviceLog
        let siblingLog = siblingResult.serviceLog

        #expect(targetLog.attachments.count == 2)
        #expect(targetLog.attachments.allSatisfy { $0.vehicle == nil && $0.serviceLog?.id == targetLog.id })
        let expectedTargetPaths = ["services/invoice-1.jpg", "services/photo-2.png"]
        let collectedTargetPaths = ServiceLogEngine.collectAttachmentPaths(for: targetLog)
        #expect(collectedTargetPaths.count == 2)
        #expect(Set(collectedTargetPaths) == Set(expectedTargetPaths))

        let collectedVehiclePaths = VehicleMediaCleanup.collectPaths(for: vehicle)
        #expect(collectedVehiclePaths.count == 4)
        #expect(
            Set(collectedVehiclePaths) == Set([
                "vehicles/hero.png",
                "services/invoice-1.jpg",
                "services/photo-2.png",
                "services/sibling.jpg"
            ])
        )

        let cleanupPaths = try ServiceLogEngine.deleteServiceLog(
            targetLog,
            from: vehicle,
            in: context
        )
        #expect(cleanupPaths.count == 2)
        #expect(Set(cleanupPaths) == Set(expectedTargetPaths))
        #expect(vehicle.serviceLogs.map(\.id) == [siblingLog.id])
        #expect(vehicle.attachments.map(\.relativePath) == ["vehicles/hero.png"])

        let remainingLogs = try context.fetch(FetchDescriptor<ServiceLog>())
        #expect(remainingLogs.map(\.id) == [siblingLog.id])

        let remainingAttachments = try context.fetch(FetchDescriptor<MediaAttachment>())
        #expect(remainingAttachments.map(\.relativePath).sorted() == [
            "services/sibling.jpg",
            "vehicles/hero.png"
        ])
    }

    @MainActor
    @Test("filteredAndSortedLogs handles category filters, multi-field search, and chronological tie-breaking")
    func logbookFilteringSearchAndChronologicalTieBreaking() throws {
        // Verify filter localization keys and category mapping
        #expect(ServiceLogFilter.all.localizationKey == "service.filter.all")
        #expect(ServiceLogFilter.ordinary.localizationKey == "enum.service_category.ordinary")
        #expect(ServiceLogFilter.unexpectedRepair.localizationKey == "enum.service_category.unexpected_repair")
        #expect(ServiceLogFilter.warranty.localizationKey == "enum.service_category.warranty")
        #expect(ServiceLogFilter.all.serviceCategory == nil)
        #expect(ServiceLogFilter.ordinary.serviceCategory == .ordinary)
        #expect(ServiceLogFilter.unexpectedRepair.serviceCategory == .unexpectedRepair)
        #expect(ServiceLogFilter.warranty.serviceCategory == .warranty)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let day1 = try Self.makeDate(year: 2026, month: 1, day: 10)
        let day2 = try Self.makeDate(year: 2026, month: 2, day: 20)
        let day3 = try Self.makeDate(year: 2026, month: 3, day: 5)

        let lowUUID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let highUUID = try #require(UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"))

        let vehicle = Vehicle(name: "Test Car", type: .car, currentCounter: 30_000)
        context.insert(vehicle)

        let logOldLowTie = ServiceLog(
            id: lowUUID,
            vehicle: vehicle,
            category: .ordinary,
            title: "Morning Oil Top-up",
            date: day1,
            counterAtService: 25_000,
            workshopName: "Alpha Motors",
            partsCost: 30,
            notes: "Checked drain plug"
        )
        let logOldHighTie = ServiceLog(
            id: highUUID,
            vehicle: vehicle,
            category: .ordinary,
            title: "Afternoon Brake Flush",
            date: day1,
            counterAtService: 25_000,
            workshopName: "Beta Racing",
            partsCost: 50,
            notes: "Motul RBF600"
        )
        let logDay2Repair = ServiceLog(
            vehicle: vehicle,
            category: .unexpectedRepair,
            title: "Sensor Swap",
            date: day2,
            counterAtService: 27_500,
            workshopName: "Officina Rossi",
            partsCost: 95,
            laborCost: 60,
            symptomDescription: "Intermittent ABS warning light",
            downtimeDays: 2
        )
        let logDay2HigherCounter = ServiceLog(
            vehicle: vehicle,
            category: .warranty,
            title: "Steering Column Recall",
            date: day2,
            counterAtService: 28_000,
            performedBy: .authorizedDealer,
            workshopName: "Dealer Nord",
            warrantyType: .officialRecall,
            claimNumber: "RCL-404",
            coveredValueEstimate: 600
        )
        let logDay3Newest = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Spark Plugs Replacement",
            date: day3,
            counterAtService: 30_000,
            workshopName: "Gamma Garage",
            partsCost: 80,
            laborCost: 70
        )

        for log in [logOldLowTie, logOldHighTie, logDay2Repair, logDay2HigherCounter, logDay3Newest] {
            context.insert(log)
        }
        try context.save()

        let allLogs = [logOldLowTie, logOldHighTie, logDay2Repair, logDay2HigherCounter, logDay3Newest]

        // Descending sort: day3 -> day2(28k) -> day2(27.5k) -> day1(highUUID) -> day1(lowUUID)
        let sortedAll = ServiceLogEngine.filteredAndSortedLogs(allLogs, filter: .all, searchText: "   ")
        let sortedAllIDs: [UUID] = sortedAll.map { $0.id }
        let expectedAllIDs: [UUID] = [
            logDay3Newest.id,
            logDay2HigherCounter.id,
            logDay2Repair.id,
            logOldHighTie.id,
            logOldLowTie.id
        ]
        #expect(sortedAllIDs == expectedAllIDs)

        // Category filters
        let ordinaryIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, filter: .ordinary).map { $0.id }
        let expectedOrdinaryIDs: [UUID] = [
            logDay3Newest.id,
            logOldHighTie.id,
            logOldLowTie.id
        ]
        #expect(ordinaryIDs == expectedOrdinaryIDs)

        let unexpectedIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, filter: .unexpectedRepair).map { $0.id }
        #expect(unexpectedIDs == [logDay2Repair.id])

        let warrantyIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, filter: .warranty).map { $0.id }
        #expect(warrantyIDs == [logDay2HigherCounter.id])

        // Multi-field case-insensitive substring matching
        let sparkPlugIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, searchText: "spark plugs").map { $0.id }
        #expect(sparkPlugIDs == [logDay3Newest.id])
        let rossiIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, searchText: "ROSSI").map { $0.id }
        #expect(rossiIDs == [logDay2Repair.id])
        let rbfIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, searchText: "rbf600").map { $0.id }
        #expect(rbfIDs == [logOldHighTie.id])
        let absIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, searchText: "abs warning").map { $0.id }
        #expect(absIDs == [logDay2Repair.id])
        let recallIDs: [UUID] = ServiceLogEngine.filteredAndSortedLogs(allLogs, searchText: "rcl-404").map { $0.id }
        #expect(recallIDs == [logDay2HigherCounter.id])

        // Combined category + search mismatch returns empty
        let mismatchLogs = ServiceLogEngine.filteredAndSortedLogs(allLogs, filter: .ordinary, searchText: "rcl-404")
        #expect(mismatchLogs.isEmpty)
    }

    @MainActor
    @Test("ServiceLogAIPrefill and empty-title sanitization provide safe defaults")
    func aiPrefillAndTitleSanitizationDefaults() throws {
        let componentID = UUID()
        let prefillDate = try Self.makeDate(year: 2026, month: 8, day: 1)

        let emptyPrefill = ServiceLogAIPrefill()
        #expect(emptyPrefill.category == nil)
        #expect(emptyPrefill.matchedComponentIDs.isEmpty)
        #expect(emptyPrefill.attachmentPaths.isEmpty)

        let populatedPrefill = ServiceLogAIPrefill(
            category: .ordinary,
            title: "30,000 km Service",
            date: prefillDate,
            counterAtService: 30_120,
            performedBy: .workshop,
            workshopName: "Officina Test",
            partsCost: 140,
            laborCost: 110,
            matchedComponentIDs: [componentID],
            notes: "Parsed from invoice",
            attachmentPaths: ["services/parsed.jpg"]
        )
        #expect(populatedPrefill.matchedComponentIDs == [componentID])
        #expect(populatedPrefill.attachmentPaths == ["services/parsed.jpg"])

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Vehicle(name: "Daily Scooter", type: .scooter, currentCounter: 5_000)
        context.insert(vehicle)

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "   ",
                date: prefillDate,
                counterAtService: 5_000,
                workshopName: "   ",
                partsCost: 25,
                laborCost: 15,
                notes: ""
            ),
            for: vehicle,
            in: context,
            language: .en,
            bundle: .main
        )
        try context.save()

        #expect(!result.serviceLog.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(result.serviceLog.workshopName == nil)
        #expect(result.serviceLog.notes == nil)
    }

    @MainActor
    @Test("Ordinary service stores usage and wear of each reset component before resetting it")
    func ordinaryServiceStoresReplacementSnapshot() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let beltDate = try Self.makeDate(year: 2024, month: 1, day: 10)
        let batteryDate = try Self.makeDate(year: 2023, month: 3, day: 15)

        let vehicle = Vehicle(
            name: "Test Car",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)

        let belt = MaintenanceComponent(
            vehicle: vehicle,
            name: "Timing Belt",
            category: .timingBelt,
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            lastResetCounter: 30_000,
            lastResetDate: beltDate,
            trackWearBonusUsage: 1_000
        )
        let battery = MaintenanceComponent(
            vehicle: vehicle,
            name: "Battery",
            category: .battery,
            triggerMode: .timeOnly,
            timeIntervalMonths: 48,
            lastResetCounter: 57_000,
            lastResetDate: batteryDate
        )
        let tyres = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Tyres",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 8_000,
            lastResetCounter: 50_000,
            isPaused: true,
            accumulatedUsageBeforePause: 2_500,
            maxHeatCycles: 10,
            currentHeatCycles: 9
        )
        context.insert(belt)
        context.insert(battery)
        context.insert(tyres)
        vehicle.components = [belt, battery, tyres]

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "Big service",
                date: serviceDate,
                counterAtService: 58_000,
                resetComponentIDs: [belt.id, battery.id, tyres.id]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        let usages = result.serviceLog.resetComponentUsages
        let wear = result.serviceLog.resetComponentWearFractions
        #expect(usages == [29_000, 1_000, 2_500])
        #expect(wear.count == 3)
        if wear.count == 3 {
            #expect(abs(wear[0] - 29_000.0 / 30_000.0) < 0.000_1)
            #expect(abs(wear[1] - 1362.0 / 1461.0) < 0.01)
            #expect(abs(wear[2] - 0.9) < 0.000_1)
        }
        #expect(belt.lastResetCounter == 58_000)
        #expect(belt.trackWearBonusUsage == 0)

        let repair = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .unexpectedRepair,
                title: "Repair",
                date: serviceDate,
                counterAtService: 58_000,
                resetComponentIDs: [belt.id]
            ),
            for: vehicle,
            in: context
        )
        #expect(repair.serviceLog.resetComponentIDs == [belt.id])
        #expect(repair.serviceLog.resetComponentUsages == [0])
        #expect(repair.serviceLog.resetComponentWearFractions == [0])

        let again = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "Second service",
                date: serviceDate,
                counterAtService: 58_000,
                resetComponentIDs: [belt.id]
            ),
            for: vehicle,
            in: context
        )
        #expect(again.serviceLog.resetComponentUsages == [0])
        #expect(again.serviceLog.resetComponentWearFractions == [0])
    }

    @Test("Every category links components; check-only for repair and warranty; suggestions for ordinary and general")
    func componentLinkRules() {
        #expect(ServiceLogEngine.resetsComponents(.ordinary))
        #expect(ServiceLogEngine.resetsComponents(.generalMaintenance))
        #expect(ServiceLogEngine.resetsComponents(.unexpectedRepair))
        #expect(ServiceLogEngine.resetsComponents(.warranty))

        #expect(!ServiceLogEngine.offersCheckOnly(.ordinary))
        #expect(!ServiceLogEngine.offersCheckOnly(.generalMaintenance))
        #expect(ServiceLogEngine.offersCheckOnly(.unexpectedRepair))
        #expect(ServiceLogEngine.offersCheckOnly(.warranty))

        #expect(ServiceLogEngine.suggestsComponents(.ordinary))
        #expect(ServiceLogEngine.suggestsComponents(.generalMaintenance))
        #expect(!ServiceLogEngine.suggestsComponents(.unexpectedRepair))
        #expect(!ServiceLogEngine.suggestsComponents(.warranty))
    }

    @MainActor
    @Test("General maintenance with front and rear tyres resets both and shows in their history")
    func generalMaintenanceResetsTyresAndShowsInHistory() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let tyreDate = try Self.makeDate(year: 2025, month: 6, day: 1)

        let vehicle = Vehicle(
            name: "Test Car",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)

        let front = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Tyres",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 8_000,
            lastResetCounter: 50_000,
            lastResetDate: tyreDate
        )
        let rear = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rear Tyres",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 6_000,
            lastResetCounter: 52_000,
            lastResetDate: tyreDate
        )
        let oil = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 50_000,
            lastResetDate: tyreDate
        )
        context.insert(front)
        context.insert(rear)
        context.insert(oil)
        vehicle.components = [front, rear, oil]

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .generalMaintenance,
                title: "Tyre change",
                date: serviceDate,
                counterAtService: 57_000,
                resetComponentIDs: [front.id, rear.id]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(result.serviceLog.resetComponentIDs == [front.id, rear.id])
        #expect(result.serviceLog.resetComponentUsages == [7_000, 5_000])
        let wear = result.serviceLog.resetComponentWearFractions
        #expect(wear.count == 2)
        if wear.count == 2 {
            #expect(abs(wear[0] - 0.875) < 0.000_1)
            #expect(abs(wear[1] - 5_000.0 / 6_000.0) < 0.000_1)
        }
        #expect(front.lastResetCounter == 57_000)
        #expect(rear.lastResetCounter == 57_000)
        #expect(front.lastResetDate == serviceDate)

        let frontEval = WearEngine.evaluate(component: front, currentCounter: 57_000, usageUnit: .kilometers)
        let rearEval = WearEngine.evaluate(component: rear, currentCounter: 57_000, usageUnit: .kilometers)
        #expect(frontEval.criticalIndex == 0)
        #expect(rearEval.criticalIndex == 0)

        #expect(oil.lastResetCounter == 50_000)
        let oilEval = WearEngine.evaluate(component: oil, currentCounter: 57_000, usageUnit: .kilometers)
        #expect(abs(oilEval.criticalIndex - 0.7) < 0.000_000_001)

        let frontHistory = ComponentHistoryHelper.costHistory(for: front.id, from: vehicle.serviceLogs)
        #expect(frontHistory.count == 1)
        #expect(frontHistory.first?.category == .generalMaintenance)
        #expect(frontHistory.first?.usageAtReplacement == 7_000)

        let rearHistory = ComponentHistoryHelper.costHistory(for: rear.id, from: vehicle.serviceLogs)
        #expect(rearHistory.count == 1)
        #expect(rearHistory.first?.category == .generalMaintenance)
        #expect(rearHistory.first?.usageAtReplacement == 5_000)

        #expect(ComponentHistoryHelper.costHistory(for: oil.id, from: vehicle.serviceLogs).isEmpty)
    }

    @MainActor
    @Test("General maintenance resets with the DEBUG example")
    func generalMaintenanceResetsDebugExample() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Vehicle(
            name: "Test Car",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)

        let oil = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            lastResetCounter: 30_000
        )
        context.insert(oil)
        vehicle.components = [oil]

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .generalMaintenance,
                title: "General maintenance",
                date: serviceDate,
                counterAtService: 57_000,
                resetComponentIDs: [oil.id]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(result.serviceLog.resetComponentUsages == [27_000])
        let wear = result.serviceLog.resetComponentWearFractions
        #expect(wear.count == 1)
        if wear.count == 1 {
            #expect(abs(wear[0] - 0.9) < 0.000_000_001)
        }
        #expect(oil.lastResetCounter == 57_000)
        let eval = WearEngine.evaluate(component: oil, currentCounter: 57_000, usageUnit: .kilometers)
        #expect(eval.criticalIndex == 0)
    }

    @MainActor
    /// Car at 57,000 km with brake pads (20,000 km interval, last reset 41,000) and a chain (25,000 km, last reset 40,000).
    @MainActor
    private static func makePadsAndChain(
        in context: ModelContext
    ) -> (vehicle: Vehicle, pads: MaintenanceComponent, chain: MaintenanceComponent) {
        let vehicle = Vehicle(
            name: "Test Car",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)
        let pads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 41_000
        )
        let chain = MaintenanceComponent(
            vehicle: vehicle,
            name: "Drive Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 25_000,
            lastResetCounter: 40_000
        )
        context.insert(pads)
        context.insert(chain)
        vehicle.components = [pads, chain]
        return (vehicle, pads, chain)
    }

    @MainActor
    @Test("Repair: replaced pads reset, checked chain unchanged")
    func repairReplacedPadsResetCheckedChainUnchanged() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let (vehicle, pads, chain) = Self.makePadsAndChain(in: context)

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .unexpectedRepair,
                title: "Brake repair",
                date: serviceDate,
                counterAtService: 57_000,
                resetComponentIDs: [pads.id],
                checkedComponentIDs: [chain.id]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(result.serviceLog.resetComponentIDs == [pads.id])
        #expect(result.serviceLog.resetComponentUsages == [16_000])
        #expect(result.serviceLog.resetComponentWearFractions == [0.8])
        #expect(result.serviceLog.checkedComponentIDs == [chain.id])
        #expect(result.serviceLog.checkedComponentUsages == [17_000])
        let checkedWear = result.serviceLog.checkedComponentWearFractions
        #expect(checkedWear.count == 1)
        if checkedWear.count == 1 {
            #expect(abs(checkedWear[0] - 0.68) < 1e-9)
        }
        #expect(result.resetComponents.map(\.id) == [pads.id])

        #expect(pads.lastResetCounter == 57_000)
        let padsEval = WearEngine.evaluate(component: pads, currentCounter: 57_000, usageUnit: .kilometers)
        #expect(padsEval.criticalIndex == 0)
        #expect(chain.lastResetCounter == 40_000)
        let chainEval = WearEngine.evaluate(component: chain, currentCounter: 57_000, usageUnit: .kilometers)
        #expect(abs(chainEval.criticalIndex - 0.68) < 1e-9)
    }

    @MainActor
    @Test("Checked only leaves 16.000 of 20.000 km unchanged")
    func checkedOnlyLeavesWearUnchanged() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let (vehicle, pads, _) = Self.makePadsAndChain(in: context)

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .warranty,
                title: "Warranty inspection",
                date: serviceDate,
                counterAtService: 57_000,
                checkedComponentIDs: [pads.id]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(result.serviceLog.resetComponentIDs.isEmpty)
        #expect(result.serviceLog.checkedComponentIDs == [pads.id])
        #expect(result.resetComponents.isEmpty)
        #expect(pads.lastResetCounter == 41_000)
        let eval = WearEngine.evaluate(component: pads, currentCounter: 57_000, usageUnit: .kilometers)
        #expect(eval.effectiveUsage == 16_000)
        #expect(abs(eval.criticalIndex - 0.8) < 1e-9)
    }

    @MainActor
    @Test("Ordinary ignores checked ids; plain repair changes nothing")
    func ordinaryIgnoresCheckedAndPlainRepairChangesNothing() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let (vehicle, pads, chain) = Self.makePadsAndChain(in: context)

        let ordinary = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .ordinary,
                title: "Service",
                date: serviceDate,
                counterAtService: 57_000,
                checkedComponentIDs: [pads.id]
            ),
            for: vehicle,
            in: context
        )
        let repair = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .unexpectedRepair,
                title: "Plain repair",
                date: serviceDate,
                counterAtService: 57_000
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(ordinary.serviceLog.checkedComponentIDs.isEmpty)
        #expect(ordinary.serviceLog.checkedComponentUsages.isEmpty)
        #expect(ordinary.serviceLog.resetComponentIDs.isEmpty)
        #expect(repair.serviceLog.checkedComponentIDs.isEmpty)
        #expect(repair.serviceLog.resetComponentIDs.isEmpty)
        #expect(pads.lastResetCounter == 41_000)
        #expect(chain.lastResetCounter == 40_000)
    }

    @MainActor
    @Test("Same id in both lists counts as replaced")
    func sameIDInBothListsCountsAsReplaced() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let (vehicle, pads, _) = Self.makePadsAndChain(in: context)

        let result = ServiceLogEngine.createServiceLog(
            draft: ServiceLogDraft(
                category: .unexpectedRepair,
                title: "Brake repair",
                date: serviceDate,
                counterAtService: 57_000,
                resetComponentIDs: [pads.id],
                checkedComponentIDs: [pads.id]
            ),
            for: vehicle,
            in: context
        )
        try context.save()

        #expect(result.serviceLog.resetComponentIDs == [pads.id])
        #expect(result.serviceLog.checkedComponentIDs.isEmpty)
        #expect(pads.lastResetCounter == 57_000)
    }
}
