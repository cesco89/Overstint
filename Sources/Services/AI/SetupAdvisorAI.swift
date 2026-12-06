import Foundation

/// Output produced by `SetupAdvisorAI.advise(request:currentDrafts:)` containing updated
/// onboarding drafts, changed component identifiers, and localized inspection highlights.
struct SetupAdvisorSuggestionResult: Sendable, Hashable {
    let updatedDrafts: [WizardComponentDraft]
    let updatedComponentIDs: [UUID]
    let keyChecks: [String]
    let rationale: String?
    let plan: SetupAdvisorPlan
}

/// On-device setup advisor orchestrator wrapping `LocalAIServiceProviding` and safely mapping
/// `SetupAdvisorPlan` recommendations onto `[WizardComponentDraft]` with unit-aware clamping
/// and user-disabled component protection.
struct SetupAdvisorAI: Sendable {
    private let aiService: any LocalAIServiceProviding
    private let aiTimeout: Duration
    private let aiGate: OnDeviceAIGate

    /// `aiTimeout` and `aiGate` are injectable for tests; the app uses 20 s and the Setup Advisor's own gate.
    init(
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        aiTimeout: Duration = OnDeviceAIRequest.defaultTimeout,
        aiGate: OnDeviceAIGate = .setupAdvisor
    ) {
        self.aiService = aiService
        self.aiTimeout = aiTimeout
        self.aiGate = aiGate
    }

    /// Returns the runtime availability of the underlying on-device AI service.
    func availability() -> AIAvailabilityStatus {
        aiService.availability()
    }

    /// Requests vehicle-tailored maintenance intervals and 2-3 key checks in `request.language`,
    /// returning sanitized draft updates while preserving disabled and paused user selections.
    /// Throws AIServiceError.timedOut when the model does not answer in time or a request is still running.
    func advise(
        request: SetupAdvisorRequest,
        currentDrafts: [WizardComponentDraft]
    ) async throws -> SetupAdvisorSuggestionResult {
        switch aiService.availability() {
        case .available:
            break
        case .unavailable(let reason):
            throw AIServiceError.unavailable(reason)
        }

        let service = aiService
        let plan = try await OnDeviceAIRequest.perform(timeout: aiTimeout, gate: aiGate) {
            try await service.suggestMaintenancePlan(request)
        }
        let mapped = Self.applyPlan(
            plan,
            to: currentDrafts,
            trackUsageMode: request.trackUsageMode,
            usageUnit: request.usageUnit
        )

        return SetupAdvisorSuggestionResult(
            updatedDrafts: mapped.drafts,
            updatedComponentIDs: mapped.updatedIDs,
            keyChecks: Self.cleanKeyChecks(plan.keyChecks),
            rationale: AIParsingHelpers.sanitizedOptionalText(plan.rationale),
            plan: plan
        )
    }

    /// Pure deterministic mapper applying `SetupAdvisorPlan` fields onto `[WizardComponentDraft]`
    /// with per-unit bounds, `TrackUsageMode` multiplier rules, and disabled-draft protection.
    static func applyPlan(
        _ plan: SetupAdvisorPlan,
        to drafts: [WizardComponentDraft],
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        overwriteDisabled: Bool = false
    ) -> (drafts: [WizardComponentDraft], updatedIDs: [UUID]) {
        var updatedDrafts: [WizardComponentDraft] = []
        updatedDrafts.reserveCapacity(drafts.count)
        var updatedIDs: [UUID] = []

        for draft in drafts {
            if !draft.isIncluded && !overwriteDisabled {
                updatedDrafts.append(draft)
                continue
            }

            var updated = draft

            if let target = targetPlanFields(for: draft.category, from: plan) {
                if updated.triggerMode != .timeOnly,
                   let validUsage = clampedUsageInterval(target.usage, unit: usageUnit) {
                    updated.usageInterval = validUsage
                }

                if updated.triggerMode != .usageOnly,
                   let validMonths = clampedTimeIntervalMonths(target.months) {
                    updated.timeIntervalMonths = validMonths
                }

                updated.trackWearMultiplier = clampedTrackMultiplier(
                    target.multiplier,
                    trackUsageMode: trackUsageMode,
                    fallback: updated.trackWearMultiplier
                )
            } else if trackUsageMode != .mixedRoadAndTrack {
                updated.trackWearMultiplier = 1.0
            }

            if updated != draft {
                updatedIDs.append(updated.id)
            }
            updatedDrafts.append(updated)
        }

        return (drafts: updatedDrafts, updatedIDs: updatedIDs)
    }

    // MARK: - Mapping & Clamping Helpers

    private struct CategoryPlanFields {
        let usage: Double?
        let months: Int?
        let multiplier: Double?
    }

    private static func targetPlanFields(
        for category: ComponentCategory,
        from plan: SetupAdvisorPlan
    ) -> CategoryPlanFields? {
        switch category {
        case .serviceTagliando:
            return CategoryPlanFields(
                usage: plan.serviceIntervalUsage,
                months: plan.serviceIntervalMonths,
                multiplier: plan.serviceTrackMultiplier
            )
        case .brakePadsFront:
            return CategoryPlanFields(
                usage: plan.brakePadsFrontUsage,
                months: nil,
                multiplier: plan.brakePadsTrackMultiplier
            )
        case .brakePadsRear:
            return CategoryPlanFields(
                usage: plan.brakePadsRearUsage,
                months: nil,
                multiplier: plan.brakePadsTrackMultiplier
            )
        case .tiresFront, .tiresRear, .tireSetSummer:
            return CategoryPlanFields(
                usage: plan.tiresUsage,
                months: plan.tiresMonths,
                multiplier: plan.tiresTrackMultiplier
            )
        case .tireSetWinter,
             .chainDrive,
             .brakeFluid,
             .suspensionFork,
             .suspensionShock,
             .valveClearance,
             .clutch,
             .battery,
             .sparkPlugs,
             .timingBelt,
             .custom:
            return nil
        }
    }

    private static func usageBounds(for unit: UsageUnit) -> ClosedRange<Double> {
        switch unit {
        case .kilometers:
            250.0...100_000.0
        case .miles:
            150.0...65_000.0
        case .hours:
            5.0...1_000.0
        case .cycles:
            5.0...500.0
        }
    }

    private static func clampedUsageInterval(_ raw: Double?, unit: UsageUnit) -> Double? {
        guard let raw, raw.isFinite, raw > 0 else {
            return nil
        }
        let bounds = usageBounds(for: unit)
        let clamped = min(bounds.upperBound, max(bounds.lowerBound, raw))
        let rounded: Double
        switch unit {
        case .kilometers, .miles:
            rounded = (clamped / 50.0).rounded() * 50.0
        case .hours, .cycles:
            rounded = clamped.rounded()
        }
        return min(bounds.upperBound, max(bounds.lowerBound, rounded))
    }

    private static func clampedTimeIntervalMonths(_ raw: Int?) -> Int? {
        guard let raw, raw > 0 else {
            return nil
        }
        return min(120, max(1, raw))
    }

    private static func clampedTrackMultiplier(
        _ raw: Double?,
        trackUsageMode: TrackUsageMode,
        fallback: Double
    ) -> Double {
        guard trackUsageMode == .mixedRoadAndTrack else {
            return 1.0
        }

        let candidate: Double? = if let raw, raw.isFinite, raw > 0 {
            raw
        } else if fallback.isFinite, fallback > 0 {
            fallback
        } else {
            nil
        }

        guard let value = candidate else {
            return 1.0
        }
        let clamped = min(8.0, max(1.0, value))
        let stepped = (clamped * 2.0).rounded() / 2.0
        return min(8.0, max(1.0, stepped))
    }

    private static func cleanKeyChecks(_ rawChecks: [String]) -> [String] {
        var seen: Set<String> = []
        var cleaned: [String] = []
        for raw in rawChecks {
            guard let sanitized = AIParsingHelpers.sanitizedOptionalText(raw) else {
                continue
            }
            let dedupeKey = sanitized.lowercased()
            guard seen.insert(dedupeKey).inserted else {
                continue
            }
            cleaned.append(sanitized)
            if cleaned.count == 3 {
                break
            }
        }
        return cleaned
    }
}
