import Foundation

// MARK: - Initial wear of wizard components

extension WizardComponentDraft {
    /// Usage interval that applies to this draft: nil for time-only components or a non-positive interval.
    var effectiveUsageInterval: Double? {
        guard triggerMode != .timeOnly,
              let interval = usageInterval, interval.isFinite, interval > 0 else {
            return nil
        }
        return interval
    }

    /// Time interval in months that applies to this draft: nil for usage-only components or months <= 0.
    var effectiveTimeIntervalMonths: Int? {
        guard triggerMode != .usageOnly,
              let months = timeIntervalMonths, months > 0 else {
            return nil
        }
        return months
    }

    /// True when the user typed the used amount or the last service date.
    var hasManualWear: Bool {
        usedSinceService != nil || lastServiceDate != nil
    }

    /// Heat cycles are tracked only on vehicles that run on track and when a maximum is set.
    func tracksHeatCycles(trackUsageMode: TrackUsageMode) -> Bool {
        trackUsageMode != .roadOnly && (maxHeatCycles ?? 0) > 0
    }

    /// Used since last service: the typed value, else the vehicle counter modulo the interval. 0 for time-only.
    func resolvedUsedSinceService(vehicleCounter: Double) -> Double {
        guard triggerMode != .timeOnly else { return 0 }
        if let usedSinceService {
            return usedSinceService.isFinite ? max(0, usedSinceService) : 0
        }
        return ComponentWearBaseline.initialUsage(
            vehicleCounter: vehicleCounter,
            usageInterval: effectiveUsageInterval,
            triggerMode: triggerMode
        )
    }

    /// Last service date: the typed date (a future one becomes today), else calculated from the vehicle age.
    func resolvedLastServiceDate(ageStart: Date?, referenceDate: Date, calendar: Calendar) -> Date {
        if triggerMode != .usageOnly, let lastServiceDate {
            let today = calendar.startOfDay(for: referenceDate)
            return lastServiceDate > referenceDate ? today : lastServiceDate
        }
        return ComponentWearBaseline.initialServiceDate(
            ageStart: ageStart,
            timeIntervalMonths: effectiveTimeIntervalMonths,
            triggerMode: triggerMode,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Stored wear baseline for this draft at the given vehicle counter.
    func wearState(
        vehicleCounter: Double,
        ageStart: Date?,
        referenceDate: Date,
        calendar: Calendar
    ) -> ComponentWearState {
        ComponentWearBaseline.state(
            used: resolvedUsedSinceService(vehicleCounter: vehicleCounter),
            lastServiceDate: resolvedLastServiceDate(
                ageStart: ageStart,
                referenceDate: referenceDate,
                calendar: calendar
            ),
            currentCounter: vehicleCounter,
            isPaused: isPaused,
            existingTrackBonus: 0,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Live wear evaluation of this draft before it is saved.
    func evaluation(
        vehicleCounter: Double,
        ageStart: Date?,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WearEvaluation {
        let tracks = tracksHeatCycles(trackUsageMode: trackUsageMode)
        let state = wearState(
            vehicleCounter: vehicleCounter,
            ageStart: ageStart,
            referenceDate: referenceDate,
            calendar: calendar
        )
        let input = ComponentWearBaseline.wearInput(
            state: state,
            currentCounter: max(0, vehicleCounter),
            triggerMode: triggerMode,
            usageInterval: effectiveUsageInterval,
            timeIntervalMonths: effectiveTimeIntervalMonths,
            isPaused: isPaused,
            maxHeatCycles: tracks ? maxHeatCycles : nil,
            currentHeatCycles: tracks ? currentHeatCycles : 0,
            warningThresholdPct: warningThresholdPct,
            usageUnit: usageUnit
        )
        return WearEngine.evaluate(input, referenceDate: referenceDate, calendar: calendar)
    }

    /// Builds the component saved for this draft, with its initial wear.
    func makeComponent(
        vehicle: Vehicle?,
        vehicleCounter: Double,
        ageStart: Date?,
        trackUsageMode: TrackUsageMode,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> MaintenanceComponent {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty
            ? L10n.string(category.localizationKey, language: language)
            : trimmedName
        let safeCounter = vehicleCounter.isFinite ? max(0, vehicleCounter) : 0
        let state = wearState(
            vehicleCounter: safeCounter,
            ageStart: ageStart,
            referenceDate: referenceDate,
            calendar: calendar
        )
        let tracks = tracksHeatCycles(trackUsageMode: trackUsageMode)
        let trimmedPart = partNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSpec = technicalSpec.trimmingCharacters(in: .whitespacesAndNewlines)

        return MaintenanceComponent(
            vehicle: vehicle,
            name: resolvedName,
            category: category,
            triggerMode: triggerMode,
            usageInterval: effectiveUsageInterval,
            timeIntervalMonths: effectiveTimeIntervalMonths,
            lastResetCounter: state.lastResetCounter,
            lastResetDate: state.lastResetDate,
            isPaused: isPaused,
            accumulatedUsageBeforePause: state.accumulatedUsageBeforePause,
            trackWearMultiplier: trackUsageMode == .mixedRoadAndTrack ? max(1.0, trackWearMultiplier) : 1.0,
            trackWearBonusUsage: 0,
            maxHeatCycles: tracks ? maxHeatCycles : nil,
            currentHeatCycles: tracks ? max(0, currentHeatCycles) : 0,
            usesTireWarmers: trackUsageMode != .roadOnly
                && TrackEngine.isTireComponentCategory(category)
                && usesTireWarmers,
            warningThresholdPct: warningThresholdPct,
            partNumber: trimmedPart.isEmpty ? nil : trimmedPart,
            technicalSpec: trimmedSpec.isEmpty ? nil : trimmedSpec
        )
    }

    /// Components saved by the wizard: one per included draft, all built with the same vehicle counter.
    static func makeComponents(
        from drafts: [WizardComponentDraft],
        vehicle: Vehicle?,
        vehicleCounter: Double,
        ageStart: Date?,
        trackUsageMode: TrackUsageMode,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [MaintenanceComponent] {
        drafts.filter(\.isIncluded).map {
            $0.makeComponent(vehicle: vehicle, vehicleCounter: vehicleCounter, ageStart: ageStart,
                             trackUsageMode: trackUsageMode, language: language,
                             referenceDate: referenceDate, calendar: calendar)
        }
    }

    /// Applies the typed "used since last service" text: empty = automatic (nil); a valid value is kept;
    /// invalid text leaves the current value unchanged.
    mutating func applyUsedText(_ text: String, language: AppLanguage) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            usedSinceService = nil
        } else if let value = NumberFieldText.parse(text, language: language) {
            usedSinceService = value
        }
    }
}
