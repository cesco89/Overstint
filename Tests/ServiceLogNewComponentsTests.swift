import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("ServiceLogNewComponents")
@MainActor
struct ServiceLogNewComponentsTests {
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

    private static func makeRoadCar(in context: ModelContext) -> Vehicle {
        let vehicle = Vehicle(
            name: "Test Car",
            type: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)
        return vehicle
    }

    @Test("General maintenance with a new rear tyre and the existing front tyre resets both")
    func generalMaintenanceResetsNewAndExisting() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Self.makeRoadCar(in: context)

        let front = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Tyre",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 8_000,
            lastResetCounter: 50_000
        )
        context.insert(front)
        vehicle.components = [front]

        let rear = MaintenanceComponent(
            vehicle: nil,
            name: "Rear Tyre",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 6_000,
            lastResetCounter: 57_000
        )

        ServiceLogNewComponents.attach([rear], to: vehicle, in: context)
        let draft = ServiceLogDraft(
            category: .generalMaintenance,
            title: "Tyres",
            date: serviceDate,
            counterAtService: 57_000,
            resetComponentIDs: [front.id, rear.id]
        )
        let result = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        #expect(vehicle.components.count == 2)
        #expect(result.serviceLog.resetComponentUsages == [7_000, 0])
        #expect(front.lastResetCounter == 57_000)
        #expect(rear.lastResetCounter == 57_000)
        #expect(ComponentHistoryHelper.costHistory(for: rear.id, from: vehicle.serviceLogs).count == 1)
        let stored = try context.fetch(FetchDescriptor<MaintenanceComponent>())
        #expect(stored.count == 2)
    }

    @Test("Already in use new component records its wear before the reset")
    func alreadyInUseRecordsWear() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let referenceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Self.makeRoadCar(in: context)

        let state = ComponentWearBaseline.initialState(
            isNew: false,
            typedUsed: nil,
            typedLastServiceDate: nil,
            vehicleCounter: 57_000,
            usageInterval: 30_000,
            timeIntervalMonths: nil,
            triggerMode: .usageOnly,
            ageStart: nil,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(state.lastResetCounter == 30_000)

        let oil = MaintenanceComponent(
            vehicle: nil,
            name: "Gearbox Oil",
            category: .custom,
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            lastResetCounter: state.lastResetCounter,
            lastResetDate: state.lastResetDate
        )
        ServiceLogNewComponents.attach([oil], to: vehicle, in: context)

        let draft = ServiceLogDraft(
            category: .ordinary,
            title: "Gearbox",
            date: referenceDate,
            counterAtService: 57_000,
            resetComponentIDs: [oil.id]
        )
        let result = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        #expect(result.serviceLog.resetComponentUsages == [27_000])
        let fractions = result.serviceLog.resetComponentWearFractions
        #expect(fractions.count == 1)
        #expect(abs((fractions.first ?? 0) - 0.9) < 1e-9)
    }

    @Test("Not attached means not created")
    func notAttachedIsNotCreated() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Self.makeRoadCar(in: context)

        _ = MaintenanceComponent(
            vehicle: nil,
            name: "Rear Tyre",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 6_000,
            lastResetCounter: 57_000
        )
        try context.save()

        let stored = try context.fetch(FetchDescriptor<MaintenanceComponent>())
        #expect(stored.isEmpty)
        #expect(vehicle.components.isEmpty)
    }

    @Test("Attach twice does not duplicate")
    func attachTwiceDoesNotDuplicate() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Self.makeRoadCar(in: context)

        let rear = MaintenanceComponent(
            vehicle: nil,
            name: "Rear Tyre",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 6_000,
            lastResetCounter: 57_000
        )
        ServiceLogNewComponents.attach([rear], to: vehicle, in: context)
        ServiceLogNewComponents.attach([rear], to: vehicle, in: context)

        #expect(vehicle.components.count == 1)
    }

    private static func makeInUseChain() -> MaintenanceComponent {
        MaintenanceComponent(
            vehicle: nil,
            name: "Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 25_000,
            lastResetCounter: 30_000
        )
    }

    @Test("Warranty with a new chain replaced creates and resets it")
    func warrantyNewChainReplacedResets() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Self.makeRoadCar(in: context)
        let chain = Self.makeInUseChain()

        ServiceLogNewComponents.attach([chain], to: vehicle, in: context)
        let draft = ServiceLogDraft(
            category: .warranty,
            title: "Chain claim",
            date: serviceDate,
            counterAtService: 57_000,
            resetComponentIDs: [chain.id]
        )
        let result = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        #expect(vehicle.components.count == 1)
        #expect(result.serviceLog.resetComponentUsages == [27_000])
        let fractions = result.serviceLog.resetComponentWearFractions
        #expect(fractions.count == 1)
        #expect(abs((fractions.first ?? 0) - 1.08) < 1e-9)
        #expect(chain.lastResetCounter == 57_000)
    }

    @Test("Warranty with a new chain checked keeps its wear")
    func warrantyNewChainCheckedKeepsWear() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Self.makeRoadCar(in: context)
        let chain = Self.makeInUseChain()

        ServiceLogNewComponents.attach([chain], to: vehicle, in: context)
        let draft = ServiceLogDraft(
            category: .warranty,
            title: "Chain claim",
            date: serviceDate,
            counterAtService: 57_000,
            checkedComponentIDs: [chain.id]
        )
        _ = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        #expect(vehicle.components.count == 1)
        #expect(chain.lastResetCounter == 30_000)
        let evaluation = WearEngine.evaluate(
            component: chain,
            currentCounter: 57_000,
            usageUnit: .kilometers,
            referenceDate: serviceDate,
            calendar: Self.utcCalendar
        )
        #expect(abs(evaluation.criticalIndex - 1.08) < 1e-9)
        let history = ComponentHistoryHelper.costHistory(for: chain.id, from: vehicle.serviceLogs)
        #expect(history.count == 1)
        #expect(history.first?.isCheckOnly == true)
    }

    @Test("Plain repair entry changes no component")
    func plainRepairChangesNoComponent() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Self.makeRoadCar(in: context)

        let pads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 41_000
        )
        context.insert(pads)
        vehicle.components = [pads]

        let draft = ServiceLogDraft(
            category: .unexpectedRepair,
            title: "Roadside fix",
            date: serviceDate,
            counterAtService: 57_000
        )
        _ = ServiceLogEngine.createServiceLog(draft: draft, for: vehicle, in: context)
        try context.save()

        #expect(vehicle.components.count == 1)
        #expect(pads.lastResetCounter == 41_000)
        let evaluation = WearEngine.evaluate(
            component: pads,
            currentCounter: 57_000,
            usageUnit: .kilometers,
            referenceDate: serviceDate,
            calendar: Self.utcCalendar
        )
        #expect(abs(evaluation.criticalIndex - 0.8) < 1e-9)
        #expect(ComponentHistoryHelper.costHistory(for: pads.id, from: vehicle.serviceLogs).isEmpty)
    }

    @Test("A failed save can be retried without duplicates")
    func failedSaveRetryHasNoDuplicates() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let serviceDate = try Self.makeDate(year: 2026, month: 12, day: 6)
        let vehicle = Self.makeRoadCar(in: context)
        let front = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Tyre",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 8_000,
            lastResetCounter: 50_000
        )
        context.insert(front)
        vehicle.components = [front]
        try context.save()

        let draft = MaintenanceComponent(
            vehicle: nil,
            name: "Rear Tyre",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 6_000,
            lastResetCounter: 57_000,
            partNumber: "RT-1"
        )

        ServiceLogNewComponents.attachCopies(of: [draft], to: vehicle, in: context)
        context.rollback()

        let afterRollback = try context.fetch(FetchDescriptor<MaintenanceComponent>())
        #expect(afterRollback.count == 1)
        #expect(draft.modelContext == nil)

        ServiceLogNewComponents.attachCopies(of: [draft], to: vehicle, in: context)
        let serviceDraft = ServiceLogDraft(
            category: .generalMaintenance,
            title: "Tyres",
            date: serviceDate,
            counterAtService: 57_000,
            resetComponentIDs: [front.id, draft.id]
        )
        _ = ServiceLogEngine.createServiceLog(draft: serviceDraft, for: vehicle, in: context)
        try context.save()

        let stored = try context.fetch(FetchDescriptor<MaintenanceComponent>())
        #expect(stored.count == 2)
        let rear = try #require(stored.first { $0.id == draft.id })
        #expect(rear.usageInterval == 6_000)
        #expect(rear.partNumber == "RT-1")
        #expect(rear.lastResetCounter == 57_000)
        #expect(draft.modelContext == nil)
    }

    @Test("Copy keeps every value")
    func copyKeepsEveryValue() {
        let draft = MaintenanceComponent(
            vehicle: nil,
            name: "Track Tyre",
            category: .tiresRear,
            triggerMode: .usageOnly,
            usageInterval: 6_000,
            lastResetCounter: 57_000,
            isPaused: true,
            accumulatedUsageBeforePause: 1_200,
            trackWearMultiplier: 1.5,
            maxHeatCycles: 16,
            currentHeatCycles: 3
        )
        let copy = ServiceLogNewComponents.copy(of: draft)

        #expect(copy !== draft)
        #expect(copy.id == draft.id)
        #expect(copy.name == draft.name)
        #expect(copy.category == draft.category)
        #expect(copy.maxHeatCycles == 16)
        #expect(copy.currentHeatCycles == 3)
        #expect(copy.trackWearMultiplier == 1.5)
        #expect(copy.accumulatedUsageBeforePause == 1_200)
        #expect(copy.isPaused)
        #expect(copy.vehicle == nil)
    }

    @Test("Attaching copies twice in one attempt adds the component once")
    func attachCopiesTwiceAddsOnce() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let vehicle = Self.makeRoadCar(in: context)
        let draft = Self.makeInUseChain()

        ServiceLogNewComponents.attachCopies(of: [draft], to: vehicle, in: context)
        ServiceLogNewComponents.attachCopies(of: [draft], to: vehicle, in: context)

        #expect(vehicle.components.count == 1)
        try context.save()
        let stored = try context.fetch(FetchDescriptor<MaintenanceComponent>()).filter { $0.id == draft.id }
        #expect(stored.count == 1)
    }
}
