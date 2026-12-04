import SwiftUI

/// Compact wear telemetry row displaying component category, status badge, optional track/heat-cycle pills,
/// progress gauge, dominant wear trigger summary, and projected due date ETA.
struct WearGaugeRow: View {
    let component: MaintenanceComponent
    let evaluation: WearEvaluation
    var projection: ProjectionResult? = nil

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = 30

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var clampedProgress: Double {
        min(1.0, max(0.0, evaluation.criticalIndex))
    }

    private var showsStatusPill: Bool {
        evaluation.status == .warning || evaluation.status == .overdue || evaluation.status == .paused
    }

    private var showsMultiplierBadge: Bool {
        component.trackWearMultiplier > 1.0
    }

    private var formattedMultiplier: String {
        let formattedNumber = component.trackWearMultiplier.formatted(
            .number
                .precision(.fractionLength(0...1))
                .locale(locale)
        )
        return L10n.format(
            "badge.track_multiplier_format",
            language: activeLanguage,
            formattedNumber
        )
    }

    private var dominantSummaryText: String {
        if let summary = evaluation.dominantTriggerSummary(language: activeLanguage) {
            return summary
        }
        if evaluation.status == .paused {
            return L10n.string("wear.row.tracking_paused", language: activeLanguage)
        }
        return L10n.string("wear.row.no_interval", language: activeLanguage)
    }

    private var formattedETADate: String? {
        guard evaluation.status != .paused,
              let earliestDueDate = projection?.earliestDueDate
        else {
            return nil
        }
        let dateText = earliestDueDate.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
        )
        return L10n.format("wear.eta_prefix", language: activeLanguage, dateText)
    }

    private var formattedProgressPercent: String {
        clampedProgress.formatted(
            .percent
                .precision(.fractionLength(0))
                .locale(locale)
        )
    }

    private var accessibilityProgressValue: String {
        var parts: [String] = []
        if evaluation.dominantTrigger != nil {
            parts.append(formattedProgressPercent)
        }
        parts.append(dominantSummaryText)
        if let formattedETADate {
            parts.append(formattedETADate)
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Image(systemName: component.category.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(evaluation.status.color)
                    .frame(width: iconSize, height: iconSize)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(evaluation.status.color.opacity(0.14))
                    )
                    .accessibilityHidden(true)

                Text(component.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Spacer(minLength: OverstintSpacing.xs)

                if showsStatusPill {
                    StatusBadge(status: evaluation.status, prefixLabel: component.name)
                } else if evaluation.dominantTrigger != nil {
                    Text(formattedProgressPercent)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }

            if showsMultiplierBadge || (evaluation.maxHeatCycles ?? 0) > 0 {
                HStack(spacing: OverstintSpacing.xs) {
                    if showsMultiplierBadge {
                        OverstintPillBadge(
                            verbatim: formattedMultiplier,
                            systemImage: "flag.checkered",
                            tint: .purple
                        )
                    }

                    if let maxHeatCycles = evaluation.maxHeatCycles, maxHeatCycles > 0 {
                        let heatText = "\(evaluation.currentHeatCycles)/\(maxHeatCycles)"
                        let heatTint: Color = (evaluation.heatCycleProgress ?? 0) >= component.warningThresholdPct
                            ? .orange
                            : .secondary
                        let heatA11y = L10n.format(
                            "wear.trigger.heat_cycles",
                            language: activeLanguage,
                            Int64(evaluation.currentHeatCycles),
                            Int64(maxHeatCycles)
                        )
                        OverstintPillBadge(
                            verbatim: heatText,
                            systemImage: "flame.fill",
                            tint: heatTint,
                            accessibilityLabel: heatA11y
                        )
                    }

                    Spacer(minLength: 0)
                }
            }

            ProgressView(value: clampedProgress, total: 1.0)
                .tint(evaluation.status.color)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: OverstintSpacing.sm) {
                Text(dominantSummaryText)
                    .font(.caption)
                    .foregroundStyle(evaluation.status == .overdue ? .red : .secondary)

                Spacer(minLength: OverstintSpacing.xs)

                if let formattedETADate {
                    Text(formattedETADate)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.vertical, OverstintSpacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilityProgressValue)
    }
}
