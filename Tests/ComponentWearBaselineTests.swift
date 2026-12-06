import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("ComponentWearBaseline")
struct ComponentWearBaselineTests {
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

    private static func evaluate(
        _ state: ComponentWearState,
        counter: Double,
        trigger: TriggerMode,
        interval: Double?,
        months: Int?,
        paused: Bool = false,
        today: Date
    ) -> WearEvaluation {
        let input = ComponentWearBaseline.wearInput(
            state: state,
            currentCounter: counter,
            triggerMode: trigger,
            usageInterval: interval,
            timeIntervalMonths: months,
            isPaused: paused,
            maxHeatCycles: nil,
            currentHeatCycles: 0,
            warningThresholdPct: 0.85,
            usageUnit: .kilometers
        )
        return WearEngine.evaluate(input, referenceDate: today, calendar: Self.utcCalendar)
    }

    @Test("Initial distance wear is the counter modulo the interval in every unit")
    func initialDistanceWearModulo() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 57_000, usageInterval: 30_000, triggerMode: .usageOnly) == 27_000)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 12_000, usageInterval: 30_000, triggerMode: .bothFirstWins) == 12_000)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 60_000, usageInterval: 30_000, triggerMode: .usageOnly) == 0)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 0, usageInterval: 30_000, triggerMode: .usageOnly) == 0)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 35_000, usageInterval: 6_000, triggerMode: .usageOnly) == 5_000)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 245.5, usageInterval: 100, triggerMode: .usageOnly) == 45.5)
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 1_250, usageInterval: 500, triggerMode: .usageOnly) == 250)

        let state = ComponentWearBaseline.state(
            used: 27_000,
            lastServiceDate: today,
            currentCounter: 57_000,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(state.lastResetCounter == 30_000)
        #expect(state.accumulatedUsageBeforePause == 0)
        #expect(state.trackWearBonusUsage == 0)
        let evaluation = Self.evaluate(state, counter: 57_000, trigger: .usageOnly, interval: 30_000, months: nil, today: today)
        let progress = try #require(evaluation.usageProgress)
        #expect(abs(progress - 0.9) < 0.000_1)
        #expect(evaluation.status == .warning)
    }

    @Test("Initial distance wear is zero without a usable interval or for time-only components")
    func initialDistanceWearNegativeCases() {
        let badIntervals: [Double?] = [nil, 0, -5, .infinity]
        for interval in badIntervals {
            #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 57_000, usageInterval: interval, triggerMode: .usageOnly) == 0)
        }
        #expect(ComponentWearBaseline.initialUsage(vehicleCounter: 57_000, usageInterval: 30_000, triggerMode: .timeOnly) == 0)
        let badCounters: [Double] = [.nan, -100, .infinity]
        for counter in badCounters {
            #expect(ComponentWearBaseline.initialUsage(vehicleCounter: counter, usageInterval: 30_000, triggerMode: .usageOnly) == 0)
        }
    }

    @Test("Initial time wear counts from the registration date modulo the interval")
    func initialTimeWearFromRegistration() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let registration = try Self.makeDate(year: 2019, month: 3, day: 15)
        let expected = try Self.makeDate(year: 2023, month: 3, day: 15)
        let date = ComponentWearBaseline.initialServiceDate(
            ageStart: registration,
            timeIntervalMonths: 48,
            triggerMode: .timeOnly,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(date == expected)
        let state = ComponentWearBaseline.state(
            used: 0,
            lastServiceDate: date,
            currentCounter: 57_000,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        let evaluation = Self.evaluate(state, counter: 57_000, trigger: .timeOnly, interval: nil, months: 48, today: today)
        let progress = try #require(evaluation.timeProgress)
        #expect(abs(progress - 1362.0 / 1461.0) < 0.000_1)
        #expect(evaluation.usageProgress == nil)
    }

    @Test("Vehicle younger than one interval starts at the registration date")
    func vehicleYoungerThanOneInterval() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let young = try Self.makeDate(year: 2025, month: 6, day: 1)
        let youngDate = ComponentWearBaseline.initialServiceDate(
            ageStart: young,
            timeIntervalMonths: 24,
            triggerMode: .timeOnly,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(youngDate == young)
        let youngState = ComponentWearBaseline.state(
            used: 0,
            lastServiceDate: youngDate,
            currentCounter: 0,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        let youngEvaluation = Self.evaluate(youngState, counter: 0, trigger: .timeOnly, interval: nil, months: 24, today: today)
        let youngProgress = try #require(youngEvaluation.timeProgress)
        #expect(abs(youngProgress - 553.0 / 730.0) < 0.000_1)

        let exact = try Self.makeDate(year: 2022, month: 12, day: 6)
        let exactDate = ComponentWearBaseline.initialServiceDate(
            ageStart: exact,
            timeIntervalMonths: 24,
            triggerMode: .timeOnly,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(exactDate == today)
        let exactState = ComponentWearBaseline.state(
            used: 0,
            lastServiceDate: exactDate,
            currentCounter: 0,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        let exactEvaluation = Self.evaluate(exactState, counter: 0, trigger: .timeOnly, interval: nil, months: 24, today: today)
        #expect(exactEvaluation.timeProgress == 0)
    }

    @Test("Unknown, future or irrelevant age gives today")
    func unknownOrIrrelevantAgeGivesToday() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let known = try Self.makeDate(year: 2019, month: 3, day: 15)
        let future = try Self.makeDate(year: 2027, month: 1, day: 10)
        func date(_ ageStart: Date?, _ months: Int?, _ mode: TriggerMode) -> Date {
            ComponentWearBaseline.initialServiceDate(
                ageStart: ageStart,
                timeIntervalMonths: months,
                triggerMode: mode,
                referenceDate: today,
                calendar: Self.utcCalendar
            )
        }
        #expect(date(nil, 48, .timeOnly) == today)
        #expect(date(future, 48, .timeOnly) == today)
        #expect(date(known, nil, .timeOnly) == today)
        #expect(date(known, 0, .timeOnly) == today)
        #expect(date(known, 48, .usageOnly) == today)
        let expected = try Self.makeDate(year: 2026, month: 3, day: 15)
        #expect(date(known, 12, .bothFirstWins) == expected)
    }

    @Test("Manual used value round-trips through WearEngine")
    func manualUsedRoundTrip() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        for counter in [57_000.0, 0.0] {
            for used in [0.0, 500.0, 27_000.0, 60_000.0] {
                let state = ComponentWearBaseline.state(
                    used: used,
                    lastServiceDate: today,
                    currentCounter: counter,
                    isPaused: false,
                    referenceDate: today,
                    calendar: Self.utcCalendar
                )
                let evaluation = Self.evaluate(state, counter: counter, trigger: .usageOnly, interval: 30_000, months: nil, today: today)
                #expect(evaluation.effectiveUsage == used)
            }
        }

        let over = ComponentWearBaseline.state(
            used: 60_000,
            lastServiceDate: today,
            currentCounter: 57_000,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(over.lastResetCounter == 0)
        #expect(over.accumulatedUsageBeforePause == 3_000)
        let overEvaluation = Self.evaluate(over, counter: 57_000, trigger: .usageOnly, interval: 30_000, months: nil, today: today)
        #expect(overEvaluation.status == .overdue)

        let atZero = ComponentWearBaseline.state(
            used: 500,
            lastServiceDate: today,
            currentCounter: 0,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(atZero.lastResetCounter == 0)
        #expect(atZero.accumulatedUsageBeforePause == 500)

        for invalid in [-50.0, Double.nan] {
            let state = ComponentWearBaseline.state(
                used: invalid,
                lastServiceDate: today,
                currentCounter: 57_000,
                isPaused: false,
                referenceDate: today,
                calendar: Self.utcCalendar
            )
            #expect(state.lastResetCounter == 57_000)
            #expect(state.accumulatedUsageBeforePause == 0)
        }
    }

    @Test("Existing track bonus is kept up to the typed value")
    func existingTrackBonusKept() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let kept = ComponentWearBaseline.state(
            used: 5_000,
            lastServiceDate: today,
            currentCounter: 20_000,
            isPaused: false,
            existingTrackBonus: 1_200,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(kept.trackWearBonusUsage == 1_200)
        #expect(kept.lastResetCounter == 16_200)
        let keptEvaluation = Self.evaluate(kept, counter: 20_000, trigger: .usageOnly, interval: 30_000, months: nil, today: today)
        #expect(keptEvaluation.effectiveUsage == 5_000)

        let capped = ComponentWearBaseline.state(
            used: 800,
            lastServiceDate: today,
            currentCounter: 20_000,
            isPaused: false,
            existingTrackBonus: 1_200,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(capped.trackWearBonusUsage == 800)
        #expect(capped.lastResetCounter == 20_000)
        let cappedEvaluation = Self.evaluate(capped, counter: 20_000, trigger: .usageOnly, interval: 30_000, months: nil, today: today)
        #expect(cappedEvaluation.effectiveUsage == 800)
    }

    @Test("A future last service date is moved back to today")
    func futureLastServiceDateMovedBack() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let future = try Self.makeDate(year: 2027, month: 1, day: 1)
        let past = try Self.makeDate(year: 2025, month: 2, day: 1)
        let movedBack = ComponentWearBaseline.state(
            used: 0,
            lastServiceDate: future,
            currentCounter: 1_000,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(movedBack.lastResetDate == today)
        let kept = ComponentWearBaseline.state(
            used: 0,
            lastServiceDate: past,
            currentCounter: 1_000,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(kept.lastResetDate == past)
    }

    @Test("Paused correction keeps usage frozen until resume and an interval change only moves progress")
    @MainActor
    func pausedCorrectionAndIntervalChange() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let start = try Self.makeDate(year: 2026, month: 1, day: 1)
        let serviceDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let vehicle = Vehicle(
            name: "Test Bike",
            type: .motorcycle,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            currentCounter: 57_000
        )
        context.insert(vehicle)
        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: "Chain",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 30_000,
            lastResetCounter: 50_000,
            lastResetDate: start,
            isPaused: true,
            trackWearBonusUsage: 0,
            maxHeatCycles: 16,
            currentHeatCycles: 3
        )
        context.insert(component)

        ComponentWearBaseline.applyCorrection(
            used: 27_000,
            lastServiceDate: serviceDate,
            currentHeatCycles: -4,
            to: component,
            currentCounter: 57_000,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(component.accumulatedUsageBeforePause == 27_000)
        #expect(component.lastResetCounter == 57_000)
        #expect(component.currentHeatCycles == 0)
        #expect(component.lastResetDate == serviceDate)

        let paused = WearEngine.evaluate(
            component: component,
            currentCounter: 57_000,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(paused.status == .paused)
        #expect(paused.effectiveUsage == 27_000)

        WearEngine.resume(component: component, currentCounter: 58_000)
        let resumed = WearEngine.evaluate(
            component: component,
            currentCounter: 59_000,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(resumed.effectiveUsage == 28_000)

        component.usageInterval = 20_000
        let tighter = WearEngine.evaluate(
            component: component,
            currentCounter: 59_000,
            usageUnit: .kilometers,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        let progress = try #require(tighter.usageProgress)
        #expect(abs(progress - 1.4) < 0.000_1)
        #expect(tighter.status == .overdue)
        #expect(tighter.effectiveUsage == 28_000)

        ComponentWearBaseline.applyCorrection(
            used: 1_000,
            lastServiceDate: serviceDate,
            currentHeatCycles: nil,
            to: component,
            currentCounter: 59_000,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        #expect(component.currentHeatCycles == 0)
    }

    @Test("Track-only vehicles count time wear from the purchase date")
    func trackOnlyUsesPurchaseDate() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let registration = try Self.makeDate(year: 2019, month: 3, day: 15)
        let purchase = try Self.makeDate(year: 2025, month: 9, day: 6)
        #expect(ComponentWearBaseline.ageStart(trackUsageMode: .trackOnly, registrationDate: registration, purchaseDate: purchase) == purchase)
        #expect(ComponentWearBaseline.ageStart(trackUsageMode: .roadOnly, registrationDate: registration, purchaseDate: purchase) == registration)
        #expect(ComponentWearBaseline.ageStart(trackUsageMode: .mixedRoadAndTrack, registrationDate: registration, purchaseDate: purchase) == registration)
        #expect(ComponentWearBaseline.ageStart(trackUsageMode: .trackOnly, registrationDate: registration, purchaseDate: nil) == nil)

        let date = ComponentWearBaseline.initialServiceDate(
            ageStart: purchase,
            timeIntervalMonths: 12,
            triggerMode: .timeOnly,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        let expected = try Self.makeDate(year: 2026, month: 9, day: 6)
        #expect(date == expected)
        let state = ComponentWearBaseline.state(
            used: 0,
            lastServiceDate: date,
            currentCounter: 0,
            isPaused: false,
            referenceDate: today,
            calendar: Self.utcCalendar
        )
        let evaluation = Self.evaluate(state, counter: 0, trigger: .timeOnly, interval: nil, months: 12, today: today)
        let progress = try #require(evaluation.timeProgress)
        #expect(abs(progress - 91.0 / 365.0) < 0.000_1)
    }

    @Test("Component added to an existing vehicle: new or already in use")
    func addedComponentNewOrInUse() throws {
        let today = try Self.makeDate(year: 2026, month: 12, day: 6)
        let registration = try Self.makeDate(year: 2019, month: 3, day: 15)
        let serviceDate = try Self.makeDate(year: 2023, month: 3, day: 15)
        func usageState(isNew: Bool, typedUsed: Double?) -> ComponentWearState {
            ComponentWearBaseline.initialState(
                isNew: isNew,
                typedUsed: typedUsed,
                typedLastServiceDate: nil,
                vehicleCounter: 57_000,
                usageInterval: 30_000,
                timeIntervalMonths: nil,
                triggerMode: .usageOnly,
                ageStart: nil,
                referenceDate: today,
                calendar: Self.utcCalendar
            )
        }
        let fresh = usageState(isNew: true, typedUsed: nil)
        #expect(fresh.lastResetCounter == 57_000)
        #expect(fresh.lastResetDate == today)
        #expect(usageState(isNew: false, typedUsed: nil).lastResetCounter == 30_000)
        #expect(usageState(isNew: false, typedUsed: 4_000).lastResetCounter == 53_000)
        #expect(usageState(isNew: true, typedUsed: 4_000).lastResetCounter == 53_000)

        func timeState(isNew: Bool, typedUsed: Double?) -> ComponentWearState {
            ComponentWearBaseline.initialState(
                isNew: isNew,
                typedUsed: typedUsed,
                typedLastServiceDate: nil,
                vehicleCounter: 57_000,
                usageInterval: 30_000,
                timeIntervalMonths: 48,
                triggerMode: .timeOnly,
                ageStart: registration,
                referenceDate: today,
                calendar: Self.utcCalendar
            )
        }
        let inUse = timeState(isNew: false, typedUsed: nil)
        #expect(inUse.lastResetDate == serviceDate)
        #expect(inUse.lastResetCounter == 57_000)
        #expect(timeState(isNew: true, typedUsed: nil).lastResetDate == today)
        #expect(timeState(isNew: false, typedUsed: 9_000).lastResetCounter == 57_000)
    }
}
