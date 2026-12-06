import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("ServiceLogWearRestore")
struct ServiceLogWearRestoreTests {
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

    /// Road car at 57_000 km with an oil component (usage only, 10_000 km) last reset at 50_000 km.
    @MainActor
    private static func makeFixture(
        in context: ModelContext
    ) throws -> (vehicle: Vehicle, oil: MaintenanceComponent) {
        let vehicle = Vehicle(
            name: "Synthetic Car",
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
            usageInterval: 10_000,
            lastResetCounter: 50_000,
            lastResetDate: try makeDate(year: 2026, month: 1, day: 10)
        )
        context.insert(oil)
        vehicle.components = [oil]
        return (vehicle, oil)
    }

    @MainActor
    @discardableResult
    private static func logService(
        _ category: ServiceCategory,
        on date: Date,
        at counter: Double,
        resetting components: [MaintenanceComponent],
        vehicle: Vehicle,
        in context: ModelContext
    ) -> ServiceLog {
        let draft = ServiceLogDraft(
            category: category,
            title: "Service",
            date: date,
            counterAtService: counter,
            resetComponentIDs: components.map(\.id)
        )
        return ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context).serviceLog
    }

    private static func criticalIndex(of component: MaintenanceComponent, vehicle: Vehicle) -> Double {
        WearEngine.evaluate(
            component: component,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit
        ).criticalIndex
    }

    @MainActor
    @Test("Restore gives back the usage at the service plus the usage since")
    func restoreAddsUsageSinceService() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let log = Self.logService(
            .generalMaintenance,
            on: try Self.makeDate(year: 2026, month: 11, day: 1),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )
        DashboardEngine.applyOdometerUpdate(vehicle: vehicle, newCounter: 58_000, in: context)

        let outcome = ServiceLogWearRestore.outcome(for: log, vehicle: vehicle)
        #expect(outcome.restores.count == 1)
        #expect(outcome.restores.first?.componentID == oil.id)
        #expect(outcome.restores.first?.used == 8_000)
        #expect(outcome.keptComponentIDs.isEmpty)

        ServiceLogWearRestore.apply(outcome.restores, to: vehicle)
        #expect(oil.lastResetCounter == 50_000)
        #expect(abs(Self.criticalIndex(of: oil, vehicle: vehicle) - 0.8) < 1e-9)
    }

    @MainActor
    @Test("Previous service date comes from the older log")
    func previousServiceDateComesFromOlderLog() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let olderDate = try Self.makeDate(year: 2026, month: 5, day: 1)
        Self.logService(.ordinary, on: olderDate, at: 52_000, resetting: [oil], vehicle: vehicle, in: context)
        let newer = Self.logService(
            .generalMaintenance,
            on: try Self.makeDate(year: 2026, month: 11, day: 1),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )
        DashboardEngine.applyOdometerUpdate(vehicle: vehicle, newCounter: 58_000, in: context)

        let outcome = ServiceLogWearRestore.outcome(for: newer, vehicle: vehicle)
        #expect(outcome.restores.count == 1)
        #expect(outcome.restores.first?.lastServiceDate == olderDate)
        // 5,000 km used at the service (57,000 - 52,000) plus 1,000 km since (58,000 - 57,000).
        #expect(outcome.restores.first?.used == 6_000)
        #expect(outcome.keptComponentIDs.isEmpty)
    }

    @MainActor
    @Test("Edited after the service is kept")
    func editedAfterServiceIsKept() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let log = Self.logService(
            .generalMaintenance,
            on: try Self.makeDate(year: 2026, month: 11, day: 1),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )
        ComponentWearBaseline.applyCorrection(
            used: 500,
            lastServiceDate: try Self.makeDate(year: 2026, month: 11, day: 20),
            currentHeatCycles: nil,
            to: oil,
            currentCounter: 57_000
        )

        let outcome = ServiceLogWearRestore.outcome(for: log, vehicle: vehicle)
        #expect(outcome.restores.isEmpty)
        #expect(outcome.keptComponentIDs == [oil.id])
    }

    @MainActor
    @Test("Serviced again is kept")
    func servicedAgainIsKept() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let first = Self.logService(
            .generalMaintenance,
            on: try Self.makeDate(year: 2026, month: 11, day: 1),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )
        Self.logService(
            .ordinary,
            on: try Self.makeDate(year: 2026, month: 11, day: 15),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )

        let outcome = ServiceLogWearRestore.outcome(for: first, vehicle: vehicle)
        #expect(outcome.restores.isEmpty)
        #expect(outcome.keptComponentIDs == [oil.id])
    }

    @MainActor
    @Test("Old log without snapshot is kept")
    func logWithoutSnapshotIsKept() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let date = try Self.makeDate(year: 2026, month: 11, day: 1)
        oil.lastResetCounter = 57_000
        oil.lastResetDate = date
        let legacy = ServiceLog(
            vehicle: vehicle,
            category: .generalMaintenance,
            title: "Legacy service",
            date: date,
            counterAtService: 57_000,
            resetComponentIDs: [oil.id]
        )
        context.insert(legacy)
        vehicle.serviceLogs.append(legacy)

        let outcome = ServiceLogWearRestore.outcome(for: legacy, vehicle: vehicle)
        #expect(outcome.restores.isEmpty)
        #expect(outcome.keptComponentIDs == [oil.id])
    }

    @MainActor
    @Test("Time-only without an earlier service is kept; with one it is restored")
    func timeOnlyNeedsEarlierService() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, _) = try Self.makeFixture(in: context)

        let battery = MaintenanceComponent(
            vehicle: vehicle,
            name: "Battery",
            triggerMode: .timeOnly,
            timeIntervalMonths: 48,
            lastResetCounter: 20_000,
            lastResetDate: try Self.makeDate(year: 2022, month: 3, day: 1)
        )
        context.insert(battery)
        vehicle.components.append(battery)

        let serviceDate = try Self.makeDate(year: 2026, month: 11, day: 1)
        let withoutHistory = Self.logService(
            .generalMaintenance,
            on: serviceDate,
            at: 57_000,
            resetting: [battery],
            vehicle: vehicle,
            in: context
        )
        let keptOutcome = ServiceLogWearRestore.outcome(for: withoutHistory, vehicle: vehicle)
        #expect(keptOutcome.restores.isEmpty)
        #expect(keptOutcome.keptComponentIDs == [battery.id])

        // Same component with an older service on record.
        let secondContainer = try Self.makeInMemoryContainer()
        let secondContext = secondContainer.mainContext
        let (secondVehicle, _) = try Self.makeFixture(in: secondContext)
        let secondBattery = MaintenanceComponent(
            vehicle: secondVehicle,
            name: "Battery",
            triggerMode: .timeOnly,
            timeIntervalMonths: 48,
            lastResetCounter: 20_000,
            lastResetDate: try Self.makeDate(year: 2022, month: 3, day: 1)
        )
        secondContext.insert(secondBattery)
        secondVehicle.components.append(secondBattery)

        let olderDate = try Self.makeDate(year: 2024, month: 3, day: 15)
        Self.logService(
            .ordinary,
            on: olderDate,
            at: 30_000,
            resetting: [secondBattery],
            vehicle: secondVehicle,
            in: secondContext
        )
        let newer = Self.logService(
            .generalMaintenance,
            on: serviceDate,
            at: 57_000,
            resetting: [secondBattery],
            vehicle: secondVehicle,
            in: secondContext
        )
        let restoredOutcome = ServiceLogWearRestore.outcome(for: newer, vehicle: secondVehicle)
        #expect(restoredOutcome.restores.count == 1)
        #expect(restoredOutcome.restores.first?.lastServiceDate == olderDate)
        #expect(restoredOutcome.keptComponentIDs.isEmpty)
    }

    @MainActor
    @Test("Deleted component is ignored")
    func deletedComponentIsIgnored() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let log = Self.logService(
            .generalMaintenance,
            on: try Self.makeDate(year: 2026, month: 11, day: 1),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )
        vehicle.components.removeAll { $0.id == oil.id }

        let outcome = ServiceLogWearRestore.outcome(for: log, vehicle: vehicle)
        #expect(outcome.restores.isEmpty)
        #expect(outcome.keptComponentIDs.isEmpty)
    }

    @MainActor
    @Test("Delete with restore and delete with keep")
    func deleteRestoringOrKeepingWear() throws {
        let serviceDate = try Self.makeDate(year: 2026, month: 11, day: 1)

        let restoreContainer = try Self.makeInMemoryContainer()
        let restoreContext = restoreContainer.mainContext
        let (restoreVehicle, restoreOil) = try Self.makeFixture(in: restoreContext)
        let restoreLog = Self.logService(
            .generalMaintenance,
            on: serviceDate,
            at: 57_000,
            resetting: [restoreOil],
            vehicle: restoreVehicle,
            in: restoreContext
        )
        DashboardEngine.applyOdometerUpdate(vehicle: restoreVehicle, newCounter: 58_000, in: restoreContext)
        try ServiceLogEngine.deleteServiceLog(
            restoreLog,
            from: restoreVehicle,
            restoringWear: true,
            in: restoreContext
        )
        #expect(restoreOil.lastResetCounter == 50_000)
        #expect(restoreVehicle.serviceLogs.isEmpty)
        #expect(ComponentHistoryHelper.costHistory(for: restoreOil.id, from: restoreVehicle.serviceLogs).isEmpty)

        let keepContainer = try Self.makeInMemoryContainer()
        let keepContext = keepContainer.mainContext
        let (keepVehicle, keepOil) = try Self.makeFixture(in: keepContext)
        let keepLog = Self.logService(
            .generalMaintenance,
            on: serviceDate,
            at: 57_000,
            resetting: [keepOil],
            vehicle: keepVehicle,
            in: keepContext
        )
        DashboardEngine.applyOdometerUpdate(vehicle: keepVehicle, newCounter: 58_000, in: keepContext)
        try ServiceLogEngine.deleteServiceLog(
            keepLog,
            from: keepVehicle,
            restoringWear: false,
            in: keepContext
        )
        #expect(keepOil.lastResetCounter == 57_000)
        #expect(abs(Self.criticalIndex(of: keepOil, vehicle: keepVehicle) - 0.1) < 1e-9)
    }


    @MainActor
    private static func makeComponent(
        _ name: String,
        category: ComponentCategory,
        interval: Double,
        lastReset: Double,
        vehicle: Vehicle,
        in context: ModelContext
    ) throws -> MaintenanceComponent {
        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: name,
            category: category,
            triggerMode: .usageOnly,
            usageInterval: interval,
            lastResetCounter: lastReset,
            lastResetDate: try makeDate(year: 2026, month: 1, day: 10)
        )
        context.insert(component)
        vehicle.components.append(component)
        return component
    }

    @MainActor
    @Test("Deleting a repair restores replaced pads and ignores the checked chain")
    func deletingRepairRestoresReplacedAndIgnoresChecked() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, _) = try Self.makeFixture(in: context)
        let pads = try Self.makeComponent(
            "Brake Pads", category: .brakePadsFront, interval: 20_000, lastReset: 41_000,
            vehicle: vehicle, in: context
        )
        let chain = try Self.makeComponent(
            "Chain", category: .chainDrive, interval: 25_000, lastReset: 40_000,
            vehicle: vehicle, in: context
        )

        let draft = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Synthetic repair",
            date: try Self.makeDate(year: 2026, month: 11, day: 1),
            counterAtService: 57_000,
            resetComponentIDs: [pads.id],
            checkedComponentIDs: [chain.id]
        )
        let log = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context).serviceLog
        DashboardEngine.applyOdometerUpdate(vehicle: vehicle, newCounter: 57_500, in: context)

        let outcome = ServiceLogWearRestore.outcome(for: log, vehicle: vehicle)
        #expect(outcome.restores.count == 1)
        #expect(outcome.restores.first?.componentID == pads.id)
        #expect(outcome.restores.first?.used == 16_500)
        #expect(outcome.keptComponentIDs.isEmpty)

        _ = try ServiceLogEngine.deleteServiceLog(log, from: vehicle, restoringWear: true, in: context)
        #expect(pads.lastResetCounter == 41_000)
        #expect(abs(Self.criticalIndex(of: pads, vehicle: vehicle) - 0.825) < 1e-9)
        #expect(chain.lastResetCounter == 40_000)
        let chainEvaluation = WearEngine.evaluate(
            component: chain,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit
        )
        #expect(chainEvaluation.effectiveUsage == 17_500)
    }

    @MainActor
    @Test("Check-only entry gives the normal delete")
    func checkOnlyEntryGivesNormalDelete() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, _) = try Self.makeFixture(in: context)
        let chain = try Self.makeComponent(
            "Chain", category: .chainDrive, interval: 25_000, lastReset: 40_000,
            vehicle: vehicle, in: context
        )

        let draft = ServiceLogDraft(
            category: .warranty,
            title: "Synthetic warranty",
            date: try Self.makeDate(year: 2026, month: 11, day: 1),
            counterAtService: 57_000,
            checkedComponentIDs: [chain.id]
        )
        let log = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context).serviceLog

        let outcome = ServiceLogWearRestore.outcome(for: log, vehicle: vehicle)
        #expect(outcome.restores.isEmpty)
        #expect(outcome.keptComponentIDs.isEmpty)

        _ = try ServiceLogEngine.deleteServiceLog(log, from: vehicle, restoringWear: true, in: context)
        #expect(chain.lastResetCounter == 40_000)
    }

    @MainActor
    @Test("A later check does not block restore")
    func laterCheckDoesNotBlockRestore() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let (vehicle, oil) = try Self.makeFixture(in: context)

        let replaced = Self.logService(
            .ordinary,
            on: try Self.makeDate(year: 2026, month: 11, day: 1),
            at: 57_000,
            resetting: [oil],
            vehicle: vehicle,
            in: context
        )
        DashboardEngine.applyOdometerUpdate(vehicle: vehicle, newCounter: 57_300, in: context)
        let checkDraft = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Synthetic check",
            date: try Self.makeDate(year: 2026, month: 11, day: 20),
            counterAtService: 57_300,
            checkedComponentIDs: [oil.id]
        )
        ServiceLogEngine.createServiceLog(draft: checkDraft, for: vehicle, in: context)

        let outcome = ServiceLogWearRestore.outcome(for: replaced, vehicle: vehicle)
        #expect(outcome.restores.count == 1)
        #expect(outcome.restores.first?.componentID == oil.id)
        #expect(outcome.restores.first?.used == 7_300)
        #expect(outcome.keptComponentIDs.isEmpty)
    }
}
