import SwiftData
import SwiftUI

// MARK: - Track Day Comparison Sheet

/// Side-by-side comparison between two track days (ideally on the same circuit),
/// surfacing best lap delta, weather/asphalt temps, hot tire pressures, and setup differences.
struct TrackDayComparisonSheet: View {
    let vehicle: Vehicle
    let primaryDay: TrackDay

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var comparisonDayID: UUID? = nil

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var resolvedPreferences: AppPreferences {
        preferences ?? AppPreferences()
    }

    private var candidateDays: [TrackDay] {
        let others = vehicle.trackDays.filter { $0.id != primaryDay.id }
        let normalizedCircuit = primaryDay.circuitName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return others.sorted { lhs, rhs in
            let lhsSame = lhs.circuitName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedCircuit
            let rhsSame = rhs.circuitName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedCircuit
            if lhsSame != rhsSame { return lhsSame }
            return lhs.date > rhs.date
        }
    }

    private var comparisonDay: TrackDay? {
        if let id = comparisonDayID, let match = candidateDays.first(where: { $0.id == id }) {
            return match
        }
        return candidateDays.first
    }

    private var activePressureUnit: TrackEngine.PressureUnitPreference {
        resolvedPreferences.effectivePressureUnit(locale: locale)
    }

    var body: some View {
        NavigationStack {
            Group {
                if candidateDays.isEmpty {
                    ContentUnavailableView(
                        L10n.string("track.compare.empty_title", language: activeLanguage),
                        systemImage: "arrow.left.arrow.right",
                        description: Text(L10n.string("track.compare.empty_subtitle", language: activeLanguage))
                    )
                } else if let other = comparisonDay {
                    ScrollView {
                        VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                            daySelectorCard(other: other)
                            lapComparisonCard(other: other)
                            conditionsComparisonCard(other: other)
                            pressuresComparisonCard(other: other)
                            setupDiffComparisonCard(other: other)
                        }
                        .padding(OverstintSpacing.lg)
                    }
                }
            }
            .navigationTitle(L10n.string("track.compare.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.done", language: activeLanguage)) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if comparisonDayID == nil {
                    comparisonDayID = candidateDays.first?.id
                }
            }
        }
    }

    private func daySelectorCard(other: TrackDay) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            Text(L10n.string("track.compare.comparing_with", language: activeLanguage))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Picker(
                L10n.string("track.compare.comparing_with", language: activeLanguage),
                selection: Binding(
                    get: { comparisonDayID ?? other.id },
                    set: { comparisonDayID = $0 }
                )
            ) {
                ForEach(candidateDays) { day in
                    Text("\(day.circuitName) · \(day.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)))")
                        .tag(day.id)
                }
            }
            .pickerStyle(.menu)
        }
        .padding(OverstintSpacing.md)
        .overstintSurfaceCard()
    }

    private func lapComparisonCard(other: TrackDay) -> some View {
        let primaryBest = TrackEngine.bestLapSeconds(for: primaryDay)
        let otherBest = TrackEngine.bestLapSeconds(for: other)

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("track.compare.best_lap_section", language: activeLanguage),
                systemImage: "stopwatch.fill"
            )
            .font(.headline)

            HStack(spacing: OverstintSpacing.md) {
                metricColumn(
                    title: shortDayLabel(primaryDay),
                    value: primaryBest.map { TrackEngine.formatLapTime($0) } ?? "—"
                )
                Divider()
                metricColumn(
                    title: shortDayLabel(other),
                    value: otherBest.map { TrackEngine.formatLapTime($0) } ?? "—"
                )
            }

            if let primaryBest, let otherBest {
                let delta = primaryBest - otherBest
                let isFaster = delta <= 0
                HStack {
                    Text(L10n.string("track.compare.delta_label", language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(TrackEngine.formatLapDelta(delta))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(isFaster ? .green : .orange)
                }
            }
        }
        .padding(OverstintSpacing.md)
        .overstintSurfaceCard()
    }

    private func conditionsComparisonCard(other: TrackDay) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("track.compare.conditions_section", language: activeLanguage),
                systemImage: "thermometer.sun.fill"
            )
            .font(.headline)

            HStack(alignment: .top, spacing: OverstintSpacing.md) {
                conditionColumn(day: primaryDay)
                Divider()
                conditionColumn(day: other)
            }
        }
        .padding(OverstintSpacing.md)
        .overstintSurfaceCard()
    }

    private func conditionColumn(day: TrackDay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(shortDayLabel(day))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(L10n.string(day.weatherCondition.localizationKey, language: activeLanguage))
                .font(.subheadline.weight(.semibold))
            if let air = day.ambientTempC {
                Text(
                    L10n.format(
                        "track.briefing.header.ambient_format",
                        language: activeLanguage,
                        resolvedPreferences.formatTemperature(fromCelsius: air, locale: locale)
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let track = day.trackTempC {
                Text(
                    L10n.format(
                        "track.briefing.header.track_format",
                        language: activeLanguage,
                        resolvedPreferences.formatTemperature(fromCelsius: track, locale: locale)
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pressuresComparisonCard(other: TrackDay) -> some View {
        let pHot = latestHotPressures(for: primaryDay)
        let oHot = latestHotPressures(for: other)

        return VStack(alignment: .leading, spacing: OverstintSpacing.md) {
            Label(
                L10n.string("track.compare.hot_pressures_section", language: activeLanguage),
                systemImage: "gauge.with.dots.needle.67percent"
            )
            .font(.headline)

            HStack(alignment: .top, spacing: OverstintSpacing.md) {
                metricColumn(
                    title: shortDayLabel(primaryDay),
                    value: formattedPressurePair(frontBar: pHot.front, rearBar: pHot.rear)
                )
                Divider()
                metricColumn(
                    title: shortDayLabel(other),
                    value: formattedPressurePair(frontBar: oHot.front, rearBar: oHot.rear)
                )
            }
        }
        .padding(OverstintSpacing.md)
        .overstintSurfaceCard()
    }

    @ViewBuilder
    private func setupDiffComparisonCard(other: TrackDay) -> some View {
        let primarySetup = primaryDay.appliedSetupID.flatMap { id in vehicle.setups.first { $0.id == id } }
        let otherSetup = other.appliedSetupID.flatMap { id in vehicle.setups.first { $0.id == id } }
        if let primarySetup, let otherSetup {
            let diffs = TrackEngine.computeSetupDiff(
                target: primarySetup,
                baseline: otherSetup,
                pressureUnit: activePressureUnit,
                language: activeLanguage
            )
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                Label(
                    L10n.string("track.compare.setup_diff_section", language: activeLanguage),
                    systemImage: "slider.horizontal.3"
                )
                .font(.headline)

                if diffs.isEmpty {
                    Text(L10n.string("track.compare.setup_identical", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(diffs) { item in
                        HStack {
                            Text(item.label)
                                .font(.caption)
                            Spacer()
                            Text(item.formattedSummary)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.purple)
                        }
                    }
                }
            }
            .padding(OverstintSpacing.md)
            .overstintSurfaceCard()
        }
    }

    private func metricColumn(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shortDayLabel(_ day: TrackDay) -> String {
        day.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    private func latestHotPressures(for day: TrackDay) -> (front: Double?, rear: Double?) {
        let sorted = day.sessions.sorted { $0.sessionNumber > $1.sessionNumber }
        let front = sorted.compactMap(\.frontPressureHotBar).first
        let rear = sorted.compactMap(\.rearPressureHotBar).first
        return (front, rear)
    }

    private func formattedPressurePair(frontBar: Double?, rearBar: Double?) -> String {
        let sym = L10n.string(activePressureUnit.localizationKey, language: activeLanguage)
        func fmt(_ bar: Double?) -> String {
            guard let bar else { return "—" }
            let converted = TrackEngine.convertPressureFromBar(bar, to: activePressureUnit)
            return converted.formatted(.number.precision(.fractionLength(1)).locale(locale))
        }
        if frontBar == nil && rearBar == nil { return "—" }
        return "F \(fmt(frontBar)) / R \(fmt(rearBar)) \(sym)"
    }
}

// MARK: - Interactive Sag Calculator Sheet (Front & Rear: Static + Dynamic)

struct SagCalculatorSheet: View {
    private enum SuspensionEnd: String, CaseIterable, Identifiable {
        case front
        case rear
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var selectedEnd: SuspensionEnd = .rear

    // Front Fork measurements (mm)
    @State private var frontUnloadedMm: Double? = nil
    @State private var frontStaticMm: Double? = nil
    @State private var frontDynamicMm: Double? = nil

    // Rear Shock measurements (mm)
    @State private var rearUnloadedMm: Double? = nil
    @State private var rearStaticMm: Double? = nil
    @State private var rearDynamicMm: Double? = nil

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var frontResult: TrackEngine.SagCalculationResult? {
        guard let l1 = frontUnloadedMm, let l2 = frontStaticMm, let l3 = frontDynamicMm else { return nil }
        return TrackEngine.calculateSag(unloadedMm: l1, staticMm: l2, riderMm: l3)
    }

    private var rearResult: TrackEngine.SagCalculationResult? {
        guard let l1 = rearUnloadedMm, let l2 = rearStaticMm, let l3 = rearDynamicMm else { return nil }
        return TrackEngine.calculateSag(unloadedMm: l1, staticMm: l2, riderMm: l3)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(
                        L10n.string("track.sag.nav_title", language: activeLanguage),
                        selection: $selectedEnd
                    ) {
                        Text(L10n.string("track.sag.end_front", language: activeLanguage))
                            .tag(SuspensionEnd.front)
                        Text(L10n.string("track.sag.end_rear", language: activeLanguage))
                            .tag(SuspensionEnd.rear)
                    }
                    .pickerStyle(.segmented)
                }

                Section(
                    L10n.string(
                        selectedEnd == .front ? "track.sag.front_measurements_section" : "track.sag.rear_measurements_section",
                        language: activeLanguage
                    )
                ) {
                    if selectedEnd == .front {
                        sagInputRow(labelKey: "track.sag.l1_unloaded", value: $frontUnloadedMm)
                        sagInputRow(labelKey: "track.sag.l2_static", value: $frontStaticMm)
                        sagInputRow(labelKey: "track.sag.l3_rider", value: $frontDynamicMm)
                    } else {
                        sagInputRow(labelKey: "track.sag.l1_unloaded", value: $rearUnloadedMm)
                        sagInputRow(labelKey: "track.sag.l2_static", value: $rearStaticMm)
                        sagInputRow(labelKey: "track.sag.l3_rider", value: $rearDynamicMm)
                    }
                }

                if let activeResult = (selectedEnd == .front ? frontResult : rearResult) {
                    Section(L10n.string("track.sag.results_section", language: activeLanguage)) {
                        LabeledContent(L10n.string("track.sag.static_sag", language: activeLanguage)) {
                            Text("\(activeResult.staticSagMm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) mm")
                                .font(.headline.monospacedDigit())
                        }
                        LabeledContent(L10n.string("track.sag.dynamic_sag", language: activeLanguage)) {
                            Text("\(activeResult.riderSagMm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) mm")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.purple)
                        }
                    }
                }

                if frontResult != nil || rearResult != nil {
                    Section(L10n.string("track.sag.summary_both_section", language: activeLanguage)) {
                        if let f = frontResult {
                            LabeledContent(L10n.string("track.sag.end_front", language: activeLanguage)) {
                                Text("S \(f.staticSagMm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) mm · D \(f.riderSagMm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) mm")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                        }
                        if let r = rearResult {
                            LabeledContent(L10n.string("track.sag.end_rear", language: activeLanguage)) {
                                Text("S \(r.staticSagMm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) mm · D \(r.riderSagMm.formatted(.number.precision(.fractionLength(0...1)).locale(locale))) mm")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                        }
                    }
                }

                Section(L10n.string("track.sag.reference_section", language: activeLanguage)) {
                    Text(L10n.string("track.sag.reference_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L10n.string("track.sag.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.done", language: activeLanguage)) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func sagInputRow(labelKey: String, value: Binding<Double?>) -> some View {
        HStack {
            Text(L10n.string(labelKey, language: activeLanguage))
            Spacer()
            TextField("0", value: value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 90)
            Text("mm")
                .foregroundStyle(.secondary)
        }
    }
}
