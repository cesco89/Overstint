import Foundation

/// Immutable `Sendable` snapshot of all parameters required to evaluate a component's wear state.
struct WearInput: Sendable, Hashable {
    var currentVehicleCounter: Double
    var lastResetCounter: Double
    var lastResetDate: Date
    var triggerMode: TriggerMode
    var usageInterval: Double?
    var timeIntervalMonths: Int?
    var isPaused: Bool
    var accumulatedUsageBeforePause: Double
    var trackWearBonusUsage: Double
    var maxHeatCycles: Int?
    var currentHeatCycles: Int
    var warningThresholdPct: Double
    var usageUnit: UsageUnit

    init(
        currentVehicleCounter: Double,
        lastResetCounter: Double,
        lastResetDate: Date,
        triggerMode: TriggerMode = .bothFirstWins,
        usageInterval: Double? = nil,
        timeIntervalMonths: Int? = nil,
        isPaused: Bool = false,
        accumulatedUsageBeforePause: Double = 0,
        trackWearBonusUsage: Double = 0,
        maxHeatCycles: Int? = nil,
        currentHeatCycles: Int = 0,
        warningThresholdPct: Double = 0.85,
        usageUnit: UsageUnit = .kilometers
    ) {
        self.currentVehicleCounter = currentVehicleCounter
        self.lastResetCounter = lastResetCounter
        self.lastResetDate = lastResetDate
        self.triggerMode = triggerMode
        self.usageInterval = usageInterval
        self.timeIntervalMonths = timeIntervalMonths
        self.isPaused = isPaused
        self.accumulatedUsageBeforePause = accumulatedUsageBeforePause
        self.trackWearBonusUsage = trackWearBonusUsage
        self.maxHeatCycles = maxHeatCycles
        self.currentHeatCycles = currentHeatCycles
        self.warningThresholdPct = warningThresholdPct
        self.usageUnit = usageUnit
    }
}

/// Pure `Sendable` output from `WearEngine.evaluate(...)`.
struct WearEvaluation: Sendable, Hashable {
    let effectiveUsage: Double
    let usageProgress: Double?
    let timeProgress: Double?
    let heatCycleProgress: Double?
    let criticalIndex: Double
    let dominantTrigger: WearTriggerType?
    let status: WearStatus
    let remainingUsage: Double?
    let remainingDays: Int?
    let timeDueDate: Date?
    let remainingHeatCycles: Int?
    let usageUnit: UsageUnit
    let usageInterval: Double?
    let currentHeatCycles: Int
    let maxHeatCycles: Int?

    init(
        effectiveUsage: Double,
        usageProgress: Double?,
        timeProgress: Double?,
        heatCycleProgress: Double?,
        criticalIndex: Double,
        dominantTrigger: WearTriggerType?,
        status: WearStatus,
        remainingUsage: Double?,
        remainingDays: Int?,
        timeDueDate: Date?,
        remainingHeatCycles: Int?,
        usageUnit: UsageUnit = .kilometers,
        usageInterval: Double? = nil,
        currentHeatCycles: Int = 0,
        maxHeatCycles: Int? = nil
    ) {
        self.effectiveUsage = effectiveUsage
        self.usageProgress = usageProgress
        self.timeProgress = timeProgress
        self.heatCycleProgress = heatCycleProgress
        self.criticalIndex = criticalIndex
        self.dominantTrigger = dominantTrigger
        self.status = status
        self.remainingUsage = remainingUsage
        self.remainingDays = remainingDays
        self.timeDueDate = timeDueDate
        self.remainingHeatCycles = remainingHeatCycles
        self.usageUnit = usageUnit
        self.usageInterval = usageInterval
        self.currentHeatCycles = currentHeatCycles
        self.maxHeatCycles = maxHeatCycles
    }

    /// Unit symbol for a usage amount shown beside it (singular `unit.hour` for 1 hour, Phase 5.1).
    private func usageUnitSymbol(for amount: Double, language: AppLanguage?, bundle: Bundle) -> String {
        L10n.string(usageUnit.shortUnitLocalizationKey(forAmount: amount), language: language, bundle: bundle)
    }

    /// Returns a localized summary describing the dominant wear constraint (`wear.trigger.*`).
    func dominantTriggerSummary(
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> String? {
        guard let dominantTrigger else { return nil }

        switch dominantTrigger {
        case .usage:
            guard let remainingUsage else { return nil }
            let locale = L10n.displayLocale(for: language)
            if let usageInterval, effectiveUsage > usageInterval {
                let overdue = Self.formattedUsageAmount(effectiveUsage - usageInterval, locale: locale)
                return L10n.format(
                    "wear.trigger.usage_overdue",
                    language: language,
                    bundle: bundle,
                    overdue,
                    usageUnitSymbol(for: effectiveUsage - usageInterval, language: language, bundle: bundle)
                )
            }
            if (usageProgress ?? 0) >= 1.0 {
                let overdue = Self.formattedUsageAmount(0, locale: locale)
                return L10n.format(
                    "wear.trigger.usage_overdue",
                    language: language,
                    bundle: bundle,
                    overdue,
                    usageUnitSymbol(for: 0, language: language, bundle: bundle)
                )
            }
            let remaining = Self.formattedUsageAmount(remainingUsage, locale: locale)
            return L10n.format(
                "wear.trigger.usage_remaining",
                language: language,
                bundle: bundle,
                remaining,
                usageUnitSymbol(for: remainingUsage, language: language, bundle: bundle)
            )

        case .time:
            guard let remainingDays else { return nil }
            if remainingDays < 0 {
                let overdueDays = abs(Int64(remainingDays))
                return L10n.format(
                    "wear.trigger.time_overdue",
                    language: language,
                    bundle: bundle,
                    overdueDays
                )
            }
            if remainingDays == 0 && (timeProgress ?? 0) >= 1.0 {
                return L10n.format(
                    "wear.trigger.time_overdue",
                    language: language,
                    bundle: bundle,
                    Int64(0)
                )
            }
            return L10n.format(
                "wear.trigger.time_remaining",
                language: language,
                bundle: bundle,
                Int64(remainingDays)
            )

        case .heatCycles:
            guard let maxHeatCycles, maxHeatCycles > 0 else { return nil }
            return L10n.format(
                "wear.trigger.heat_cycles",
                language: language,
                bundle: bundle,
                Int64(max(0, currentHeatCycles)),
                Int64(maxHeatCycles)
            )
        }
    }

    private static func formattedUsageAmount(_ value: Double, locale: Locale) -> String {
        max(0, value).formatted(
            .number
                .precision(.fractionLength(0...1))
                .locale(locale)
        )
    }
}

/// Stateless domain engine computing component wear percentages, dominant triggers, and pause/reset transitions.
enum WearEngine: Sendable {
    /// Evaluates wear progress and traffic-light status from a `Sendable` snapshot.
    static func evaluate(
        _ input: WearInput,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WearEvaluation {
        let pausedAccumulated = max(0, input.accumulatedUsageBeforePause)
        let trackBonus = max(0, input.trackWearBonusUsage)
        let activeDelta = input.isPaused ? 0 : max(0, input.currentVehicleCounter - input.lastResetCounter)
        let effectiveUsage = pausedAccumulated + activeDelta + trackBonus

        let usageProgress: Double?
        let remainingUsage: Double?
        let activeUsageInterval: Double?
        if input.triggerMode != .timeOnly, let interval = input.usageInterval, interval > 0 {
            usageProgress = effectiveUsage / interval
            remainingUsage = max(0, interval - effectiveUsage)
            activeUsageInterval = interval
        } else {
            usageProgress = nil
            remainingUsage = nil
            activeUsageInterval = nil
        }

        let timeProgress: Double?
        let timeDueDate: Date?
        let remainingDays: Int?
        if input.triggerMode != .usageOnly, let months = input.timeIntervalMonths, months > 0 {
            let dueDate = calendar.date(byAdding: .month, value: months, to: input.lastResetDate) ?? input.lastResetDate
            let totalSeconds = max(86_400, dueDate.timeIntervalSince(input.lastResetDate))
            let elapsedSeconds = max(0, referenceDate.timeIntervalSince(input.lastResetDate))
            timeProgress = elapsedSeconds / totalSeconds
            timeDueDate = dueDate
            remainingDays = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: referenceDate),
                to: calendar.startOfDay(for: dueDate)
            ).day
        } else {
            timeProgress = nil
            timeDueDate = nil
            remainingDays = nil
        }

        let clampedHeatCycles = max(0, input.currentHeatCycles)
        let heatCycleProgress: Double?
        let remainingHeatCycles: Int?
        let activeMaxHeatCycles: Int?
        if let maxCycles = input.maxHeatCycles, maxCycles > 0 {
            heatCycleProgress = Double(clampedHeatCycles) / Double(maxCycles)
            remainingHeatCycles = max(0, maxCycles - clampedHeatCycles)
            activeMaxHeatCycles = maxCycles
        } else {
            heatCycleProgress = nil
            remainingHeatCycles = nil
            activeMaxHeatCycles = nil
        }

        var candidates: [(trigger: WearTriggerType, progress: Double)] = []
        if let usageProgress {
            candidates.append((.usage, usageProgress))
        }
        if let timeProgress {
            candidates.append((.time, timeProgress))
        }
        if let heatCycleProgress {
            candidates.append((.heatCycles, heatCycleProgress))
        }

        let dominant = candidates.max { $0.progress < $1.progress }
        let criticalIndex = dominant?.progress ?? 0
        let dominantTrigger = dominant?.trigger

        let status: WearStatus
        if input.isPaused {
            status = .paused
        } else if criticalIndex >= 1.0 {
            status = .overdue
        } else if criticalIndex >= input.warningThresholdPct {
            status = .warning
        } else {
            status = .ok
        }

        return WearEvaluation(
            effectiveUsage: effectiveUsage,
            usageProgress: usageProgress,
            timeProgress: timeProgress,
            heatCycleProgress: heatCycleProgress,
            criticalIndex: criticalIndex,
            dominantTrigger: dominantTrigger,
            status: status,
            remainingUsage: remainingUsage,
            remainingDays: remainingDays,
            timeDueDate: timeDueDate,
            remainingHeatCycles: remainingHeatCycles,
            usageUnit: input.usageUnit,
            usageInterval: activeUsageInterval,
            currentHeatCycles: clampedHeatCycles,
            maxHeatCycles: activeMaxHeatCycles
        )
    }

    /// Convenience `@Model` adapter evaluating a `MaintenanceComponent` against a vehicle's current counter.
    static func evaluate(
        component: MaintenanceComponent,
        currentCounter: Double,
        usageUnit: UsageUnit,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WearEvaluation {
        let input = WearInput(
            currentVehicleCounter: currentCounter,
            lastResetCounter: component.lastResetCounter,
            lastResetDate: component.lastResetDate,
            triggerMode: component.triggerMode,
            usageInterval: component.usageInterval,
            timeIntervalMonths: component.timeIntervalMonths,
            isPaused: component.isPaused,
            accumulatedUsageBeforePause: component.accumulatedUsageBeforePause,
            trackWearBonusUsage: component.trackWearBonusUsage,
            maxHeatCycles: component.maxHeatCycles,
            currentHeatCycles: component.currentHeatCycles,
            warningThresholdPct: component.warningThresholdPct,
            usageUnit: usageUnit
        )
        return evaluate(input, referenceDate: referenceDate, calendar: calendar)
    }

    /// Freezes accumulated road/counter usage before pausing a component (e.g., swapping seasonal tire sets).
    static func pause(component: MaintenanceComponent, currentCounter: Double) {
        guard !component.isPaused else { return }
        component.accumulatedUsageBeforePause += max(0, currentCounter - component.lastResetCounter)
        component.isPaused = true
    }

    /// Resumes tracking a previously paused component from `currentCounter` without retroactively counting pause miles.
    static func resume(component: MaintenanceComponent, currentCounter: Double) {
        guard component.isPaused else { return }
        component.lastResetCounter = currentCounter
        component.isPaused = false
    }

    /// Resets a component's wear counters, pause accumulator, track wear bonus, and heat cycles after service.
    static func reset(component: MaintenanceComponent, at counter: Double, date: Date = .now) {
        component.lastResetCounter = counter
        component.lastResetDate = date
        component.accumulatedUsageBeforePause = 0
        component.trackWearBonusUsage = 0
        component.currentHeatCycles = 0
    }
}
