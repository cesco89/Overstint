import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("WearEngine")
struct WearEngineTests {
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

    @Test("Usage-only evaluation transitions across OK, warning, and overdue thresholds")
    func usageOnlyStatusThresholds() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 1, day: 1)

        let okEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 15_000,
                lastResetCounter: 10_000,
                lastResetDate: resetDate,
                triggerMode: .usageOnly,
                usageInterval: 10_000,
                timeIntervalMonths: 12,
                warningThresholdPct: 0.85,
                usageUnit: .kilometers
            ),
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )
        #expect(okEval.effectiveUsage == 5_000)
        #expect(okEval.usageProgress == 0.50)
        #expect(okEval.timeProgress == nil)
        #expect(okEval.remainingUsage == 5_000)
        #expect(okEval.dominantTrigger == .usage)
        #expect(okEval.status == .ok)

        let warningEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 18_500,
                lastResetCounter: 10_000,
                lastResetDate: resetDate,
                triggerMode: .usageOnly,
                usageInterval: 10_000,
                warningThresholdPct: 0.85,
                usageUnit: .kilometers
            ),
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )
        #expect(warningEval.effectiveUsage == 8_500)
        #expect(warningEval.usageProgress == 0.85)
        #expect(warningEval.remainingUsage == 1_500)
        #expect(warningEval.dominantTrigger == .usage)
        #expect(warningEval.status == .warning)

        let exactDueEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 20_000,
                lastResetCounter: 10_000,
                lastResetDate: resetDate,
                triggerMode: .usageOnly,
                usageInterval: 10_000,
                warningThresholdPct: 0.85,
                usageUnit: .kilometers
            ),
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )
        #expect(exactDueEval.usageProgress == 1.00)
        #expect(exactDueEval.remainingUsage == 0)
        #expect(exactDueEval.status == .overdue)

        let pastDueEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 22_000,
                lastResetCounter: 10_000,
                lastResetDate: resetDate,
                triggerMode: .usageOnly,
                usageInterval: 10_000,
                warningThresholdPct: 0.85,
                usageUnit: .kilometers
            ),
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )
        #expect(pastDueEval.effectiveUsage == 12_000)
        #expect(pastDueEval.usageProgress == 1.20)
        #expect(pastDueEval.remainingUsage == 0)
        #expect(pastDueEval.status == .overdue)
    }

    @Test("Negative counter regression and negative accumulators clamp safely to zero")
    func negativeCounterRegressionGuard() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 2, day: 1)

        let eval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 12_000,
                lastResetCounter: 15_000,
                lastResetDate: resetDate,
                triggerMode: .usageOnly,
                usageInterval: 10_000,
                accumulatedUsageBeforePause: -500,
                trackWearBonusUsage: -250
            ),
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )

        #expect(eval.effectiveUsage == 0)
        #expect(eval.usageProgress == 0)
        #expect(eval.remainingUsage == 10_000)
        #expect(eval.criticalIndex == 0)
        #expect(eval.status == .ok)
    }

    @Test("Zero and nil intervals produce finite values without NaN or infinity")
    func zeroAndNilIntervalsGuard() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 1, day: 1)
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)

        let zeroEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 5_000,
                lastResetCounter: 0,
                lastResetDate: resetDate,
                triggerMode: .bothFirstWins,
                usageInterval: 0,
                timeIntervalMonths: 0,
                maxHeatCycles: 0,
                currentHeatCycles: 4
            ),
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(zeroEval.usageProgress == nil)
        #expect(zeroEval.timeProgress == nil)
        #expect(zeroEval.heatCycleProgress == nil)
        #expect(zeroEval.remainingUsage == nil)
        #expect(zeroEval.timeDueDate == nil)
        #expect(zeroEval.remainingDays == nil)
        #expect(zeroEval.remainingHeatCycles == nil)
        #expect(zeroEval.criticalIndex.isFinite)
        #expect(!zeroEval.criticalIndex.isNaN)
        #expect(zeroEval.criticalIndex == 0)
        #expect(zeroEval.dominantTrigger == nil)
        #expect(zeroEval.status == .ok)

        let nilEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 5_000,
                lastResetCounter: 0,
                lastResetDate: resetDate,
                triggerMode: .bothFirstWins,
                usageInterval: nil,
                timeIntervalMonths: nil,
                maxHeatCycles: nil
            ),
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(nilEval.usageProgress == nil)
        #expect(nilEval.timeProgress == nil)
        #expect(nilEval.heatCycleProgress == nil)
        #expect(nilEval.criticalIndex == 0)
        #expect(nilEval.dominantTrigger == nil)
        #expect(nilEval.status == .ok)
    }

    @Test("Time-only evaluation handles 12/24-month calendar additions, overdue dates, and past-reference clamping")
    func timeOnlyEvaluation() throws {
        let reset12m = try Self.makeDate(year: 2025, month: 1, day: 1)
        let midYear = try Self.makeDate(year: 2025, month: 7, day: 2)
        let overdueDate = try Self.makeDate(year: 2026, month: 2, day: 1)
        let beforeReset = try Self.makeDate(year: 2024, month: 12, day: 1)

        let midEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 25_000,
                lastResetCounter: 10_000,
                lastResetDate: reset12m,
                triggerMode: .timeOnly,
                usageInterval: 5_000,
                timeIntervalMonths: 12
            ),
            referenceDate: midYear,
            calendar: Self.utcCalendar
        )
        #expect(midEval.usageProgress == nil)
        #expect(midEval.timeDueDate == (try Self.makeDate(year: 2026, month: 1, day: 1)))
        let midProgress = try #require(midEval.timeProgress)
        #expect(midProgress > 0.49 && midProgress < 0.51)
        #expect(midEval.dominantTrigger == .time)
        #expect(midEval.status == .ok)

        let overdueEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 10_000,
                lastResetCounter: 10_000,
                lastResetDate: reset12m,
                triggerMode: .timeOnly,
                timeIntervalMonths: 12
            ),
            referenceDate: overdueDate,
            calendar: Self.utcCalendar
        )
        let overdueProgress = try #require(overdueEval.timeProgress)
        #expect(overdueProgress > 1.0)
        #expect(overdueEval.remainingDays == -31)
        #expect(overdueEval.status == .overdue)
        #expect(overdueEval.dominantTrigger == .time)

        let clampedEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 10_000,
                lastResetCounter: 10_000,
                lastResetDate: reset12m,
                triggerMode: .timeOnly,
                timeIntervalMonths: 12
            ),
            referenceDate: beforeReset,
            calendar: Self.utcCalendar
        )
        #expect(clampedEval.timeProgress == 0)
        #expect(clampedEval.status == .ok)

        let leapReset = try Self.makeDate(year: 2024, month: 2, day: 29)
        let twentyFourMonthEval = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 0,
                lastResetCounter: 0,
                lastResetDate: leapReset,
                triggerMode: .timeOnly,
                timeIntervalMonths: 24
            ),
            referenceDate: leapReset,
            calendar: Self.utcCalendar
        )
        #expect(twentyFourMonthEval.timeDueDate == (try Self.makeDate(year: 2026, month: 2, day: 28)))
    }

    @Test("Dual trigger (.bothFirstWins) switches dominantTrigger between usage and time")
    func dualTriggerDominanceSwitching() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 1, day: 1)

        let usageDominant = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 19_000,
                lastResetCounter: 10_000,
                lastResetDate: resetDate,
                triggerMode: .bothFirstWins,
                usageInterval: 10_000,
                timeIntervalMonths: 12,
                warningThresholdPct: 0.85
            ),
            referenceDate: try Self.makeDate(year: 2026, month: 4, day: 1),
            calendar: Self.utcCalendar
        )
        #expect(usageDominant.usageProgress == 0.90)
        #expect((usageDominant.timeProgress ?? 1) < 0.30)
        #expect(usageDominant.dominantTrigger == .usage)
        #expect(usageDominant.criticalIndex == 0.90)
        #expect(usageDominant.status == .warning)

        let timeDominant = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 12_000,
                lastResetCounter: 10_000,
                lastResetDate: resetDate,
                triggerMode: .bothFirstWins,
                usageInterval: 10_000,
                timeIntervalMonths: 12,
                warningThresholdPct: 0.85
            ),
            referenceDate: try Self.makeDate(year: 2026, month: 12, day: 1),
            calendar: Self.utcCalendar
        )
        let timeProgress = try #require(timeDominant.timeProgress)
        #expect(timeDominant.usageProgress == 0.20)
        #expect(timeProgress > 0.90)
        #expect(timeDominant.dominantTrigger == .time)
        #expect(timeDominant.criticalIndex == timeProgress)
        #expect(timeDominant.status == .warning)
    }

    @Test("Heat-cycle trigger computes fractional progress and forces overdue at limit despite low road mileage")
    func heatCycleTriggerDominance() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 1, day: 1)
        let refDate = try Self.makeDate(year: 2026, month: 2, day: 1)

        let fiveOfSix = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 500,
                lastResetCounter: 0,
                lastResetDate: resetDate,
                triggerMode: .bothFirstWins,
                usageInterval: 10_000,
                timeIntervalMonths: 12,
                maxHeatCycles: 6,
                currentHeatCycles: 5,
                warningThresholdPct: 0.85
            ),
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        let heatProgress = try #require(fiveOfSix.heatCycleProgress)
        #expect(abs(heatProgress - (5.0 / 6.0)) < 0.000_001)
        #expect(fiveOfSix.remainingHeatCycles == 1)
        #expect(fiveOfSix.dominantTrigger == .heatCycles)
        #expect(fiveOfSix.status == .ok)

        let sixOfSix = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 500,
                lastResetCounter: 0,
                lastResetDate: resetDate,
                triggerMode: .bothFirstWins,
                usageInterval: 10_000,
                timeIntervalMonths: 12,
                maxHeatCycles: 6,
                currentHeatCycles: 6,
                warningThresholdPct: 0.85
            ),
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(sixOfSix.heatCycleProgress == 1.0)
        #expect(sixOfSix.remainingHeatCycles == 0)
        #expect(sixOfSix.dominantTrigger == .heatCycles)
        #expect(sixOfSix.status == .overdue)
    }

    @MainActor
    @Test("Paused state freezes accumulated usage above 100% and SwiftData pause/resume/reset adapters behave accurately")
    func pausedFreezeAndSwiftDataAdapters() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 1, day: 1)
        let serviceDate = try Self.makeDate(year: 2026, month: 6, day: 15)

        let pausedOverdueInput = WearEngine.evaluate(
            WearInput(
                currentVehicleCounter: 45_000,
                lastResetCounter: 20_000,
                lastResetDate: resetDate,
                triggerMode: .usageOnly,
                usageInterval: 10_000,
                isPaused: true,
                accumulatedUsageBeforePause: 12_000
            ),
            referenceDate: serviceDate,
            calendar: Self.utcCalendar
        )
        #expect(pausedOverdueInput.effectiveUsage == 12_000)
        #expect(pausedOverdueInput.usageProgress == 1.20)
        #expect(pausedOverdueInput.status == .paused)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Track Coupe",
            type: .car,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 10_000
        )
        context.insert(vehicle)

        let summerTires = MaintenanceComponent(
            vehicle: vehicle,
            name: "Summer Tire Set",
            category: .tireSetSummer,
            triggerMode: .bothFirstWins,
            usageInterval: 10_000,
            timeIntervalMonths: 24,
            lastResetCounter: 10_000,
            lastResetDate: resetDate,
            maxHeatCycles: 8
        )
        context.insert(summerTires)
        try context.save()

        vehicle.currentCounter = 13_500
        WearEngine.pause(component: summerTires, currentCounter: vehicle.currentCounter)
        #expect(summerTires.isPaused)
        #expect(summerTires.accumulatedUsageBeforePause == 3_500)

        // Repeat pause must remain idempotent and not double-accumulate.
        WearEngine.pause(component: summerTires, currentCounter: 15_000)
        #expect(summerTires.accumulatedUsageBeforePause == 3_500)

        // Vehicle runs 5,500 km on winter set while summer set is paused.
        vehicle.currentCounter = 19_000
        let whilePaused = WearEngine.evaluate(
            component: summerTires,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit,
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )
        #expect(whilePaused.status == .paused)
        #expect(whilePaused.effectiveUsage == 3_500)

        WearEngine.resume(component: summerTires, currentCounter: vehicle.currentCounter)
        #expect(!summerTires.isPaused)
        #expect(summerTires.lastResetCounter == 19_000)
        #expect(summerTires.accumulatedUsageBeforePause == 3_500)

        vehicle.currentCounter = 20_500
        summerTires.trackWearBonusUsage = 400
        summerTires.currentHeatCycles = 4

        let afterResume = WearEngine.evaluate(
            component: summerTires,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit,
            referenceDate: serviceDate,
            calendar: Self.utcCalendar
        )
        #expect(afterResume.effectiveUsage == 5_400)
        #expect(afterResume.status == .ok)

        WearEngine.reset(component: summerTires, at: vehicle.currentCounter, date: serviceDate)
        try context.save()

        #expect(summerTires.lastResetCounter == 20_500)
        #expect(summerTires.lastResetDate == serviceDate)
        #expect(summerTires.accumulatedUsageBeforePause == 0)
        #expect(summerTires.trackWearBonusUsage == 0)
        #expect(summerTires.currentHeatCycles == 0)

        let afterReset = WearEngine.evaluate(
            component: summerTires,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit,
            referenceDate: serviceDate,
            calendar: Self.utcCalendar
        )
        #expect(afterReset.effectiveUsage == 0)
        #expect(afterReset.status == .ok)
    }

    @MainActor
    @Test("trackWearBonusUsage increases effectiveUsage without mutating vehicle currentCounter")
    func trackWearBonusAddsWithoutMutatingOdometer() throws {
        let resetDate = try Self.makeDate(year: 2026, month: 3, day: 1)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Daytona 675",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 12_000
        )
        context.insert(vehicle)

        let pads = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 5_000,
            lastResetCounter: 10_000,
            lastResetDate: resetDate,
            trackWearMultiplier: 2.5,
            trackWearBonusUsage: 750
        )
        context.insert(pads)
        try context.save()

        let eval = WearEngine.evaluate(
            component: pads,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit,
            referenceDate: resetDate,
            calendar: Self.utcCalendar
        )

        #expect(eval.effectiveUsage == 2_750)
        #expect(eval.usageProgress == 0.55)
        #expect(eval.remainingUsage == 2_250)
        #expect(vehicle.currentCounter == 12_000)
    }
}
