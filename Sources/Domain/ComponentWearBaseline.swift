import Foundation

/// Stored wear baseline of a component, as written to `MaintenanceComponent`.
struct ComponentWearState: Sendable, Hashable {
    var lastResetCounter: Double
    var lastResetDate: Date
    var accumulatedUsageBeforePause: Double
    var trackWearBonusUsage: Double
}

/// Rules turning "used since last service" and "last service" into the stored baseline, and estimating both
/// for a new vehicle (total counter modulo interval; vehicle age modulo months). Never writes service history.
enum ComponentWearBaseline: Sendable {
    /// Usage already counted toward the next service of a new vehicle: counter modulo interval.
    /// 0 for time-only components, without a finite positive interval, or for a non-finite / non-positive counter.
    static func initialUsage(vehicleCounter: Double, usageInterval: Double?, triggerMode: TriggerMode) -> Double {
        guard triggerMode != .timeOnly,
              let interval = usageInterval, interval.isFinite, interval > 0,
              vehicleCounter.isFinite, vehicleCounter > 0 else {
            return 0
        }
        return max(0, vehicleCounter.truncatingRemainder(dividingBy: interval))
    }

    /// Last service date implied by the vehicle age: latest `ageStart + k × months` (k ≥ 0) not after the start
    /// of `referenceDate`'s day. Start of that day when the age is unknown or in the future, without months,
    /// or for usage-only components.
    static func initialServiceDate(
        ageStart: Date?,
        timeIntervalMonths: Int?,
        triggerMode: TriggerMode,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date {
        let today = calendar.startOfDay(for: referenceDate)
        guard triggerMode != .usageOnly,
              let months = timeIntervalMonths, months > 0,
              let ageStart else {
            return today
        }
        let start = calendar.startOfDay(for: ageStart)
        guard start <= today else { return today }
        let elapsedMonths = max(0, calendar.dateComponents([.month], from: start, to: today).month ?? 0)
        var periods = elapsedMonths / months
        while periods > 0 {
            if let candidate = calendar.date(byAdding: .month, value: periods * months, to: start),
               candidate <= today {
                return candidate
            }
            periods -= 1
        }
        return start
    }

    /// Reference date for time-based initial wear: the purchase date for track-only vehicles (no registration),
    /// otherwise the registration date. nil when unknown (time wear then starts today).
    static func ageStart(trackUsageMode: TrackUsageMode, registrationDate: Date?, purchaseDate: Date?) -> Date? {
        trackUsageMode == .trackOnly ? purchaseDate : registrationDate
    }

    /// Initial state of a component added later to an existing vehicle. `isNew`: typed values else 0 used and
    /// today; otherwise typed values else the vehicle rules (`initialUsage`, `initialServiceDate`).
    static func initialState(
        isNew: Bool,
        typedUsed: Double?,
        typedLastServiceDate: Date?,
        vehicleCounter: Double,
        usageInterval: Double?,
        timeIntervalMonths: Int?,
        triggerMode: TriggerMode,
        ageStart: Date?,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ComponentWearState {
        let calculatedUsed = isNew
            ? 0
            : initialUsage(vehicleCounter: vehicleCounter, usageInterval: usageInterval, triggerMode: triggerMode)
        let calculatedDate = isNew
            ? calendar.startOfDay(for: referenceDate)
            : initialServiceDate(
                ageStart: ageStart,
                timeIntervalMonths: timeIntervalMonths,
                triggerMode: triggerMode,
                referenceDate: referenceDate,
                calendar: calendar
            )
        let used = triggerMode == .timeOnly ? 0 : (typedUsed ?? calculatedUsed)
        let date = triggerMode == .usageOnly ? calculatedDate : (typedLastServiceDate ?? calculatedDate)
        return state(
            used: used,
            lastServiceDate: date,
            currentCounter: vehicleCounter,
            isPaused: false,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Baseline for which `WearEngine` returns `effectiveUsage == used` at `currentCounter`.
    /// The existing track bonus is kept up to `used`; the rest is road usage (pause accumulator when paused).
    /// A `lastServiceDate` after `referenceDate` becomes the start of `referenceDate`'s day.
    static func state(
        used: Double,
        lastServiceDate: Date,
        currentCounter: Double,
        isPaused: Bool,
        existingTrackBonus: Double = 0,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ComponentWearState {
        let safeUsed = used.isFinite ? max(0, used) : 0
        let safeCounter = currentCounter.isFinite ? max(0, currentCounter) : 0
        let safeBonus = existingTrackBonus.isFinite ? max(0, existingTrackBonus) : 0
        let bonus = min(safeBonus, safeUsed)
        let roadUsage = safeUsed - bonus
        let date = lastServiceDate > referenceDate ? calendar.startOfDay(for: referenceDate) : lastServiceDate
        if isPaused {
            return ComponentWearState(
                lastResetCounter: safeCounter,
                lastResetDate: date,
                accumulatedUsageBeforePause: roadUsage,
                trackWearBonusUsage: bonus
            )
        }
        return ComponentWearState(
            lastResetCounter: max(0, safeCounter - roadUsage),
            lastResetDate: date,
            accumulatedUsageBeforePause: max(0, roadUsage - safeCounter),
            trackWearBonusUsage: bonus
        )
    }

    /// `WearInput` for a live preview of a state before it is saved.
    static func wearInput(
        state: ComponentWearState,
        currentCounter: Double,
        triggerMode: TriggerMode,
        usageInterval: Double?,
        timeIntervalMonths: Int?,
        isPaused: Bool,
        maxHeatCycles: Int?,
        currentHeatCycles: Int,
        warningThresholdPct: Double,
        usageUnit: UsageUnit
    ) -> WearInput {
        WearInput(
            currentVehicleCounter: currentCounter,
            lastResetCounter: state.lastResetCounter,
            lastResetDate: state.lastResetDate,
            triggerMode: triggerMode,
            usageInterval: usageInterval,
            timeIntervalMonths: timeIntervalMonths,
            isPaused: isPaused,
            accumulatedUsageBeforePause: state.accumulatedUsageBeforePause,
            trackWearBonusUsage: state.trackWearBonusUsage,
            maxHeatCycles: maxHeatCycles,
            currentHeatCycles: max(0, currentHeatCycles),
            warningThresholdPct: warningThresholdPct,
            usageUnit: usageUnit
        )
    }

    /// Writes a state into a component. Creates no service history entry.
    static func apply(_ state: ComponentWearState, to component: MaintenanceComponent) {
        component.lastResetCounter = state.lastResetCounter
        component.lastResetDate = state.lastResetDate
        component.accumulatedUsageBeforePause = state.accumulatedUsageBeforePause
        component.trackWearBonusUsage = state.trackWearBonusUsage
    }

    /// Manual correction from the component screen or the Wear tab (pause state and track bonus come from the
    /// component). `currentHeatCycles` nil leaves heat cycles unchanged; negative values become 0.
    static func applyCorrection(
        used: Double,
        lastServiceDate: Date,
        currentHeatCycles: Int?,
        to component: MaintenanceComponent,
        currentCounter: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        let newState = state(
            used: used,
            lastServiceDate: lastServiceDate,
            currentCounter: currentCounter,
            isPaused: component.isPaused,
            existingTrackBonus: component.trackWearBonusUsage,
            referenceDate: referenceDate,
            calendar: calendar
        )
        apply(newState, to: component)
        if let currentHeatCycles {
            component.currentHeatCycles = max(0, currentHeatCycles)
        }
    }
}
