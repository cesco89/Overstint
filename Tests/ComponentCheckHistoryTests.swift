import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("ComponentCheckHistory")
struct ComponentCheckHistoryTests {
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

    /// Road car at 57_000 km with brake pads (20_000 km interval) last reset at 41_000 km.
    @MainActor
    private static func makeFixture(
        in context: ModelContext
    ) throws -> (vehicle: Vehicle, pads: MaintenanceComponent) {
        let vehicle = Vehicle(
            name: "Synthetic Car",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)
        let pads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 41_000,
            lastResetDate: try makeDate(year: 2026, month: 1, day: 10)
        )
        context.insert(pads)
        vehicle.components = [pads]
        return (vehicle, pads)
    }

    @MainActor
    @Test("A check appears in history with its wear")
    func checkAppearsInHistoryWithWear() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, pads) = try Self.makeFixture(in: context)

        let draft = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Synthetic repair",
            date: try Self.makeDate(year: 2026, month: 12, day: 6),
            counterAtService: 57_000,
            checkedComponentIDs: [pads.id]
        )
        let log = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context).serviceLog

        let history = ComponentHistoryHelper.costHistory(for: pads.id, from: [log])
        #expect(history.count == 1)
        #expect(history.first?.isCheckOnly == true)
        #expect(history.first?.usageAtReplacement == 16_000)
        let wear = try #require(history.first?.wearAtReplacement)
        #expect(abs(wear - 0.8) < 1e-9)
        #expect(history.first?.category == .unexpectedRepair)
        #expect(pads.lastResetCounter == 41_000)
    }

    @MainActor
    @Test("A check does not fill or anchor replacement distance")
    func checkDoesNotFillOrAnchorDistance() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, pads) = try Self.makeFixture(in: context)

        let older = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Older",
            date: try Self.makeDate(year: 2026, month: 3, day: 1),
            counterAtService: 30_000,
            resetComponentIDs: [pads.id]
        )
        let check = ServiceLog(
            vehicle: vehicle,
            category: .unexpectedRepair,
            title: "Check",
            date: try Self.makeDate(year: 2026, month: 5, day: 1),
            counterAtService: 45_000,
            checkedComponentIDs: [pads.id],
            checkedComponentUsages: [12_000],
            checkedComponentWearFractions: [0.6]
        )
        let newer = ServiceLog(
            vehicle: vehicle,
            category: .ordinary,
            title: "Newer",
            date: try Self.makeDate(year: 2026, month: 8, day: 1),
            counterAtService: 50_000,
            resetComponentIDs: [pads.id]
        )
        for log in [older, check, newer] {
            context.insert(log)
        }

        let history = ComponentHistoryHelper.costHistory(for: pads.id, from: [older, check, newer])
        #expect(history.count == 3)
        #expect(history.map(\.id) == [newer.id, check.id, older.id])
        #expect(history[0].isCheckOnly == false)
        #expect(history[0].usageAtReplacement == 20_000)
        #expect(history[1].isCheckOnly == true)
        #expect(history[1].usageAtReplacement == 12_000)
        #expect(history[2].usageAtReplacement == nil)
    }

    @MainActor
    @Test("Unrelated component has no entry")
    func unrelatedComponentHasNoEntry() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, pads) = try Self.makeFixture(in: context)
        let chain = MaintenanceComponent(
            vehicle: vehicle,
            name: "Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 25_000,
            lastResetCounter: 40_000,
            lastResetDate: try Self.makeDate(year: 2026, month: 1, day: 10)
        )
        context.insert(chain)

        let draft = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Synthetic repair",
            date: try Self.makeDate(year: 2026, month: 12, day: 6),
            counterAtService: 57_000,
            checkedComponentIDs: [pads.id]
        )
        let log = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context).serviceLog

        #expect(ComponentHistoryHelper.costHistory(for: chain.id, from: [log]).isEmpty)
    }

    @MainActor
    @Test("Last cost paid skips a newer check")
    func lastCostPaidSkipsNewerCheck() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, pads) = try Self.makeFixture(in: context)

        let replacement = ServiceLogDraft(
            category: .ordinary,
            title: "Synthetic replacement",
            date: try Self.makeDate(year: 2026, month: 10, day: 1),
            counterAtService: 57_000,
            partsCost: 100,
            laborCost: 20,
            resetComponentIDs: [pads.id]
        )
        let replacementLog = ServiceLogEngine.createServiceLog(draft: replacement, for: vehicle, in: context).serviceLog

        vehicle.currentCounter = 57_500
        let check = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Synthetic check",
            date: try Self.makeDate(year: 2026, month: 11, day: 15),
            counterAtService: 57_500,
            partsCost: 0,
            laborCost: 80,
            checkedComponentIDs: [pads.id]
        )
        let checkLog = ServiceLogEngine.createServiceLog(draft: check, for: vehicle, in: context).serviceLog

        let history = ComponentHistoryHelper.costHistory(for: pads.id, from: vehicle.serviceLogs)
        #expect(history.count == 2)
        #expect(history.first?.id == checkLog.id)
        #expect(history.first?.isCheckOnly == true)
        #expect(history.first?.totalCost == 80)

        let last = try #require(ComponentHistoryHelper.lastCostPaid(for: pads.id, from: vehicle.serviceLogs))
        #expect(last.id == replacementLog.id)
        #expect(last.totalCost == 120)
        #expect(last.category == .ordinary)
    }

    @MainActor
    @Test("Last cost paid is nil when a component was only checked")
    func lastCostPaidNilForCheckOnly() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, _) = try Self.makeFixture(in: context)
        let chain = MaintenanceComponent(
            vehicle: vehicle,
            name: "Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 25_000,
            lastResetCounter: 40_000,
            lastResetDate: try Self.makeDate(year: 2026, month: 1, day: 10)
        )
        context.insert(chain)
        vehicle.components.append(chain)

        let draft = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Synthetic check",
            date: try Self.makeDate(year: 2026, month: 11, day: 15),
            counterAtService: 57_000,
            partsCost: 0,
            laborCost: 80,
            checkedComponentIDs: [chain.id]
        )
        _ = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)

        #expect(ComponentHistoryHelper.costHistory(for: chain.id, from: vehicle.serviceLogs).count == 1)
        #expect(ComponentHistoryHelper.lastCostPaid(for: chain.id, from: vehicle.serviceLogs) == nil)

        let handBuilt = ComponentCostHistoryEntry(
            date: try Self.makeDate(year: 2026, month: 11, day: 15),
            counterAtService: 57_000,
            title: "Hand-built check",
            category: .unexpectedRepair,
            totalCost: 80,
            checkedComponentIDs: [chain.id],
            isCheckOnly: true
        )
        #expect(ComponentHistoryHelper.lastCostPaid(for: chain.id, from: [handBuilt]) == nil)
    }
}
