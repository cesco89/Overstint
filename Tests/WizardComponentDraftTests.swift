import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("WizardComponentDraft wear")
struct WizardComponentDraftTests {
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

    /// Container and one synthetic vehicle inserted in it (the container must stay alive during the test).
    @MainActor
    private static func makeVehicle(
        mode: TrackUsageMode = .roadOnly,
        counter: Double
    ) throws -> (ModelContainer, Vehicle) {
        let container = try makeInMemoryContainer()
        let vehicle = Vehicle(name: "Synthetic", trackUsageMode: mode, currentCounter: counter)
        container.mainContext.insert(vehicle)
        return (container, vehicle)
    }

    private static func today() throws -> Date {
        try makeDate(year: 2026, month: 12, day: 6)
    }

    private static func makeComponent(
        _ draft: WizardComponentDraft,
        vehicle: Vehicle,
        counter: Double,
        ageStart: Date? = nil,
        mode: TrackUsageMode = .roadOnly
    ) throws -> MaintenanceComponent {
        draft.makeComponent(
            vehicle: vehicle,
            vehicleCounter: counter,
            ageStart: ageStart,
            trackUsageMode: mode,
            language: .en,
            referenceDate: try today(),
            calendar: utcCalendar
        )
    }

    private static func evaluate(
        _ draft: WizardComponentDraft,
        counter: Double,
        ageStart: Date? = nil,
        mode: TrackUsageMode = .roadOnly,
        unit: UsageUnit = .kilometers
    ) throws -> WearEvaluation {
        draft.evaluation(
            vehicleCounter: counter,
            ageStart: ageStart,
            trackUsageMode: mode,
            usageUnit: unit,
            referenceDate: try today(),
            calendar: utcCalendar
        )
    }

    @MainActor
    @Test("Calculated distance wear is the counter modulo the interval")
    func calculatedDistanceWear() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 57_000)
        _ = container
        let draft = WizardComponentDraft(
            category: .chainDrive,
            name: "Chain",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        let evaluation = try Self.evaluate(draft, counter: 57_000)
        #expect(evaluation.effectiveUsage == 27_000)
        let progress = try #require(evaluation.usageProgress)
        #expect(abs(progress - 0.9) < 0.000_1)

        let component = try Self.makeComponent(draft, vehicle: vehicle, counter: 57_000)
        #expect(component.lastResetCounter == 30_000)
        #expect(component.accumulatedUsageBeforePause == 0)
        #expect(component.trackWearBonusUsage == 0)
        #expect(component.lastResetDate == (try Self.today()))
        #expect(component.name == "Chain")
    }

    @MainActor
    @Test("Changing the interval recalculates a calculated value but keeps a typed one")
    func intervalChangeKeepsTypedValue() throws {
        var draft = WizardComponentDraft(
            category: .chainDrive,
            name: "Chain",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        draft.usageInterval = 20_000
        let calculated = try Self.evaluate(draft, counter: 57_000)
        #expect(calculated.effectiveUsage == 17_000)
        let calculatedProgress = try #require(calculated.usageProgress)
        #expect(abs(calculatedProgress - 0.85) < 0.000_1)

        draft.usedSinceService = 5_000
        let typed = try Self.evaluate(draft, counter: 57_000)
        #expect(typed.effectiveUsage == 5_000)
        let typedProgress = try #require(typed.usageProgress)
        #expect(abs(typedProgress - 0.25) < 0.000_1)

        draft.usedSinceService = nil
        let restored = try Self.evaluate(draft, counter: 57_000)
        #expect(restored.effectiveUsage == 17_000)
    }

    @MainActor
    @Test("Odometer 0 starts at zero wear")
    func odometerZeroStartsAtZero() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 0)
        _ = container
        let draft = WizardComponentDraft(
            category: .chainDrive,
            name: "Chain",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        let evaluation = try Self.evaluate(draft, counter: 0)
        #expect(evaluation.effectiveUsage == 0)
        #expect(evaluation.usageProgress == 0)
        let component = try Self.makeComponent(draft, vehicle: vehicle, counter: 0)
        #expect(component.lastResetCounter == 0)
    }

    @MainActor
    @Test("Time-only wear follows the vehicle age and never gets distance")
    func timeOnlyFollowsAge() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 57_000)
        _ = container
        let ageStart = try Self.makeDate(year: 2019, month: 3, day: 15)
        var draft = WizardComponentDraft(
            category: .custom,
            name: "Battery",
            triggerMode: .timeOnly,
            usageInterval: 10_000,
            timeIntervalMonths: 48
        )
        let expectedDate = try Self.makeDate(year: 2023, month: 3, day: 15)
        #expect(
            draft.resolvedLastServiceDate(
                ageStart: ageStart,
                referenceDate: try Self.today(),
                calendar: Self.utcCalendar
            ) == expectedDate
        )

        let component = try Self.makeComponent(draft, vehicle: vehicle, counter: 57_000, ageStart: ageStart)
        #expect(component.lastResetDate == expectedDate)
        #expect(component.lastResetCounter == 57_000)
        #expect(component.usageInterval == nil)

        let evaluation = try Self.evaluate(draft, counter: 57_000, ageStart: ageStart)
        #expect(evaluation.usageProgress == nil)
        let timeProgress = try #require(evaluation.timeProgress)
        #expect(abs(timeProgress - 1362.0 / 1461.0) < 0.000_1)

        draft.usedSinceService = 5_000
        #expect(draft.resolvedUsedSinceService(vehicleCounter: 57_000) == 0)
        let typedComponent = try Self.makeComponent(draft, vehicle: vehicle, counter: 57_000, ageStart: ageStart)
        #expect(typedComponent.lastResetCounter == 57_000)
    }

    @MainActor
    @Test("Unknown age starts today and typed dates are clamped")
    func unknownAgeAndTypedDates() throws {
        let today = try Self.today()
        var draft = WizardComponentDraft(
            category: .custom,
            name: "Battery",
            triggerMode: .timeOnly,
            usageInterval: nil,
            timeIntervalMonths: 48
        )
        #expect(
            draft.resolvedLastServiceDate(ageStart: nil, referenceDate: today, calendar: Self.utcCalendar) == today
        )
        let evaluation = try Self.evaluate(draft, counter: 1_000)
        #expect(evaluation.timeProgress == 0)

        draft.lastServiceDate = try Self.makeDate(year: 2027, month: 3, day: 1)
        #expect(
            draft.resolvedLastServiceDate(ageStart: nil, referenceDate: today, calendar: Self.utcCalendar) == today
        )

        let past = try Self.makeDate(year: 2026, month: 6, day: 6)
        draft.lastServiceDate = past
        #expect(
            draft.resolvedLastServiceDate(ageStart: nil, referenceDate: today, calendar: Self.utcCalendar) == past
        )

        var usageOnly = WizardComponentDraft(
            category: .chainDrive,
            name: "Chain",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        usageOnly.lastServiceDate = past
        #expect(
            usageOnly.resolvedLastServiceDate(ageStart: nil, referenceDate: today, calendar: Self.utcCalendar) == today
        )
    }

    @MainActor
    @Test("Distance-and-time component resolves both independently")
    func bothTriggersResolveIndependently() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 57_000)
        _ = container
        let ageStart = try Self.makeDate(year: 2019, month: 3, day: 15)
        let draft = WizardComponentDraft(
            category: .custom,
            name: "Oil",
            triggerMode: .bothFirstWins,
            usageInterval: 15_000,
            timeIntervalMonths: 12
        )
        let evaluation = try Self.evaluate(draft, counter: 57_000, ageStart: ageStart)
        #expect(evaluation.effectiveUsage == 12_000)
        let progress = try #require(evaluation.usageProgress)
        #expect(abs(progress - 0.8) < 0.000_1)

        let component = try Self.makeComponent(draft, vehicle: vehicle, counter: 57_000, ageStart: ageStart)
        #expect(component.lastResetCounter == 45_000)
        #expect(component.lastResetDate == (try Self.makeDate(year: 2026, month: 3, day: 15)))
    }

    @MainActor
    @Test("Paused component keeps the wear in the pause accumulator")
    func pausedKeepsWearInAccumulator() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 57_000)
        _ = container
        let draft = WizardComponentDraft(
            category: .chainDrive,
            name: "Chain",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil,
            isPaused: true
        )
        let component = try Self.makeComponent(draft, vehicle: vehicle, counter: 57_000)
        #expect(component.isPaused)
        #expect(component.accumulatedUsageBeforePause == 27_000)
        #expect(component.lastResetCounter == 57_000)
        let evaluation = try Self.evaluate(draft, counter: 57_000)
        #expect(evaluation.status == .paused)
    }

    @MainActor
    @Test("Track multiplier is not applied retroactively and heat cycles are asked only on track")
    func trackMultiplierAndHeatCycles() throws {
        let (container, mixedVehicle) = try Self.makeVehicle(mode: .mixedRoadAndTrack, counter: 57_000)
        _ = container
        let mixedDraft = WizardComponentDraft(
            category: .chainDrive,
            name: "Chain",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil,
            trackWearMultiplier: 2.0
        )
        let mixedEvaluation = try Self.evaluate(mixedDraft, counter: 57_000, mode: .mixedRoadAndTrack)
        #expect(mixedEvaluation.effectiveUsage == 27_000)
        let mixedComponent = try Self.makeComponent(
            mixedDraft,
            vehicle: mixedVehicle,
            counter: 57_000,
            mode: .mixedRoadAndTrack
        )
        #expect(mixedComponent.trackWearBonusUsage == 0)
        #expect(mixedComponent.trackWearMultiplier == 2.0)

        var tyreDraft = WizardComponentDraft(
            category: .tiresFront,
            name: "Front tyre",
            triggerMode: .usageOnly,
            usageInterval: 100,
            timeIntervalMonths: nil,
            maxHeatCycles: 16
        )
        tyreDraft.currentHeatCycles = 7
        let trackEvaluation = try Self.evaluate(tyreDraft, counter: 245.5, mode: .trackOnly, unit: .hours)
        #expect(trackEvaluation.effectiveUsage == 45.5)
        let trackComponent = try Self.makeComponent(
            tyreDraft,
            vehicle: mixedVehicle,
            counter: 245.5,
            mode: .trackOnly
        )
        #expect(trackComponent.currentHeatCycles == 7)
        #expect(trackComponent.maxHeatCycles == 16)
        let heatProgress = try #require(trackEvaluation.heatCycleProgress)
        #expect(abs(heatProgress - 0.4375) < 0.000_1)

        let roadComponent = try Self.makeComponent(
            tyreDraft,
            vehicle: mixedVehicle,
            counter: 245.5,
            mode: .roadOnly
        )
        #expect(roadComponent.maxHeatCycles == nil)
        #expect(roadComponent.currentHeatCycles == 0)
        #expect(roadComponent.trackWearMultiplier == 1.0)
        #expect(roadComponent.usesTireWarmers == false)
    }

    @MainActor
    @Test("Empty name falls back to the category name")
    func emptyNameFallsBackToCategory() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 1_000)
        _ = container
        let draft = WizardComponentDraft(category: .custom, name: "  ")
        let component = try Self.makeComponent(draft, vehicle: vehicle, counter: 1_000)
        #expect(component.name == L10n.string(ComponentCategory.custom.localizationKey, language: .en))
    }

    @MainActor
    @Test("Track-only time wear counts from the purchase date")
    func trackOnlyCountsFromPurchaseDate() throws {
        let (container, vehicle) = try Self.makeVehicle(mode: .trackOnly, counter: 120)
        _ = container
        let purchase = try Self.makeDate(year: 2025, month: 9, day: 6)
        let draft = WizardComponentDraft(
            category: .custom,
            name: "Coolant",
            triggerMode: .timeOnly,
            usageInterval: nil,
            timeIntervalMonths: 12
        )
        let trackAgeStart = ComponentWearBaseline.ageStart(
            trackUsageMode: .trackOnly,
            registrationDate: nil,
            purchaseDate: purchase
        )
        let component = try Self.makeComponent(
            draft,
            vehicle: vehicle,
            counter: 120,
            ageStart: trackAgeStart,
            mode: .trackOnly
        )
        #expect(component.lastResetDate == (try Self.makeDate(year: 2026, month: 9, day: 6)))
        let evaluation = try Self.evaluate(
            draft,
            counter: 120,
            ageStart: trackAgeStart,
            mode: .trackOnly,
            unit: .hours
        )
        let timeProgress = try #require(evaluation.timeProgress)
        #expect(abs(timeProgress - 91.0 / 365.0) < 0.000_1)

        let roadAgeStart = ComponentWearBaseline.ageStart(
            trackUsageMode: .roadOnly,
            registrationDate: nil,
            purchaseDate: purchase
        )
        #expect(roadAgeStart == nil)
        let roadComponent = try Self.makeComponent(draft, vehicle: vehicle, counter: 120, ageStart: roadAgeStart)
        #expect(roadComponent.lastResetDate == (try Self.today()))
        let roadEvaluation = try Self.evaluate(draft, counter: 120, ageStart: roadAgeStart)
        #expect(roadEvaluation.timeProgress == 0)
    }

    @MainActor
    @Test("Wizard builder uses the vehicle counter and keeps wear after an odometer update")
    func builderUsesVehicleCounterAndKeepsWear() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 57_000)
        let valve = WizardComponentDraft(
            category: .valveClearance,
            name: "Valve check",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        let oil = WizardComponentDraft(
            category: .serviceTagliando,
            name: "Oil",
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            timeIntervalMonths: nil,
            isIncluded: false
        )
        let today = try Self.today()
        let components = WizardComponentDraft.makeComponents(
            from: [valve, oil],
            vehicle: vehicle,
            vehicleCounter: 57_000,
            ageStart: nil,
            trackUsageMode: .roadOnly,
            language: .en,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(components.count == 1)
        let component = try #require(components.first)
        #expect(component.lastResetCounter == 30_000)
        let initial = WearEngine.evaluate(
            component: component,
            currentCounter: 57_000,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(abs(initial.criticalIndex - 0.9) < 1e-9)

        vehicle.components.append(component)
        container.mainContext.insert(component)
        _ = DashboardEngine.applyOdometerUpdate(
            vehicle: vehicle,
            newCounter: 57_010,
            recordedAt: today,
            in: container.mainContext
        )
        #expect(component.lastResetCounter == 30_000)
        let updated = WearEngine.evaluate(
            component: component,
            currentCounter: vehicle.currentCounter,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(abs(updated.criticalIndex - 27_010.0 / 30_000.0) < 1e-6)
        #expect(updated.effectiveUsage == 27_010)
    }

    @MainActor
    @Test("Counter 0 gives 0 % and a pinned 0 blocks the rule")
    func counterZeroAndPinnedZeroGiveNoWear() throws {
        let (container, vehicle) = try Self.makeVehicle(counter: 0)
        _ = container
        let today = try Self.today()
        let draft = WizardComponentDraft(
            category: .valveClearance,
            name: "Valve check",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        let atZero = try #require(WizardComponentDraft.makeComponents(
            from: [draft],
            vehicle: vehicle,
            vehicleCounter: 0,
            ageStart: nil,
            trackUsageMode: .roadOnly,
            language: .en,
            referenceDate: today,
            calendar: Self.utcCalendar
        ).first)
        #expect(atZero.lastResetCounter == 0)
        let zeroEvaluation = WearEngine.evaluate(
            component: atZero,
            currentCounter: 0,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(zeroEvaluation.criticalIndex == 0)

        var pinned = draft
        pinned.usedSinceService = 0
        let pinnedComponent = try #require(WizardComponentDraft.makeComponents(
            from: [pinned],
            vehicle: vehicle,
            vehicleCounter: 57_000,
            ageStart: nil,
            trackUsageMode: .roadOnly,
            language: .en,
            referenceDate: today,
            calendar: Self.utcCalendar
        ).first)
        #expect(pinnedComponent.lastResetCounter == 57_000)
        let pinnedEvaluation = WearEngine.evaluate(
            component: pinnedComponent,
            currentCounter: 57_000,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(pinnedEvaluation.criticalIndex == 0)
    }

    @Test("Clearing the used text returns to the automatic value")
    func clearingUsedTextReturnsToAutomatic() {
        var draft = WizardComponentDraft(
            category: .valveClearance,
            name: "Valve check",
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            timeIntervalMonths: nil
        )
        draft.applyUsedText("12000", language: .it)
        #expect(draft.usedSinceService == 12_000)
        draft.applyUsedText("12000,5", language: .it)
        #expect(draft.usedSinceService == 12_000.5)
        draft.applyUsedText("abc", language: .it)
        #expect(draft.usedSinceService == 12_000.5)
        draft.applyUsedText("", language: .it)
        #expect(draft.usedSinceService == nil)
        #expect(draft.resolvedUsedSinceService(vehicleCounter: 57_000) == 27_000)
        draft.applyUsedText("27.000", language: .it)
        #expect(draft.usedSinceService == 27_000)
        draft.applyUsedText("0", language: .en)
        #expect(draft.usedSinceService == 0)
    }
}
