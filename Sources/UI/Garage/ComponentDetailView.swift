import SwiftData
import SwiftUI
import UIKit

/// Full telemetry, configuration, specs, track metadata, and automatic Last Cost Paid history
/// detail screen for a single `MaintenanceComponent`.
struct ComponentDetailView: View {
    private enum CopiedField: Equatable {
        case partNumber
        case technicalSpec
    }

    let vehicle: Vehicle
    @Bindable var component: MaintenanceComponent

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var copiedField: CopiedField? = nil
    @State private var copyToken: Int = 0
    @State private var pauseHapticToken: Int = 0
    @State private var copyHapticToken: Int = 0
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""
    @State private var isShowingDeleteConfirm: Bool = false
    @State private var isShowingWearEditor: Bool = false
    @State private var intervalText: String = ""
    @State private var didLoadIntervalText: Bool = false

    @ScaledMetric(relativeTo: .title2) private var progressRingSize: CGFloat = 72

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var effectiveCurrencyCode: String {
        (preferences ?? AppPreferences()).effectiveCurrencyCode(locale: locale)
    }

    private var resolvedNavigationTitle: String {
        let trimmed = component.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return L10n.string(component.category.localizationKey, language: activeLanguage)
    }

    private var shouldShowTrackOrTireSection: Bool {
        vehicle.trackUsageMode != .roadOnly
            || component.maxHeatCycles != nil
            || component.trackWearMultiplier > 1.0
            || TrackEngine.isTireComponentCategory(component.category)
    }

    private var trimmedPartNumber: String? {
        normalizedNonEmpty(component.partNumber)
    }

    private var trimmedTechnicalSpec: String? {
        normalizedNonEmpty(component.technicalSpec)
    }

    private var trimmedPurchaseURL: String? {
        normalizedNonEmpty(component.purchaseURL)
    }

    private var validPurchaseURL: URL? {
        guard let raw = trimmedPurchaseURL,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    // MARK: - Form Bindings

    private var usageIntervalBinding: Binding<Double?> {
        let source = $component.usageInterval
        return Binding(
            get: { source.wrappedValue },
            set: { newValue in
                if let newValue, newValue > 0 {
                    source.wrappedValue = newValue
                } else {
                    source.wrappedValue = nil
                }
            }
        )
    }

    private var intervalTextBinding: Binding<String> {
        Binding(
            get: { intervalText },
            set: { newText in
                intervalText = newText
                usageIntervalBinding.wrappedValue = NumberFieldText.parse(newText, language: activeLanguage)
            }
        )
    }

    private var hasTimeIntervalBinding: Binding<Bool> {
        let source = $component.timeIntervalMonths
        return Binding(
            get: { source.wrappedValue != nil },
            set: { isEnabled in
                source.wrappedValue = isEnabled ? max(1, source.wrappedValue ?? 12) : nil
            }
        )
    }

    private var timeIntervalMonthsBinding: Binding<Int> {
        let source = $component.timeIntervalMonths
        return Binding(
            get: { max(1, source.wrappedValue ?? 12) },
            set: { newValue in
                source.wrappedValue = max(1, min(120, newValue))
            }
        )
    }

    private var clampedWarningThreshold: Double {
        min(0.95, max(0.70, component.warningThresholdPct))
    }

    private var warningThresholdBinding: Binding<Double> {
        let source = $component.warningThresholdPct
        return Binding(
            get: { min(0.95, max(0.70, source.wrappedValue)) },
            set: { newValue in
                let clamped = min(0.95, max(0.70, newValue))
                source.wrappedValue = (clamped * 100.0).rounded() / 100.0
            }
        )
    }

    private var trackMultiplierBinding: Binding<Double> {
        let source = $component.trackWearMultiplier
        return Binding(
            get: { min(8.0, max(1.0, source.wrappedValue)) },
            set: { newValue in
                let clamped = min(8.0, max(1.0, newValue))
                source.wrappedValue = (clamped * 2.0).rounded() / 2.0
            }
        )
    }

    private var hasMaxHeatCyclesBinding: Binding<Bool> {
        let source = $component.maxHeatCycles
        return Binding(
            get: { source.wrappedValue != nil },
            set: { isEnabled in
                source.wrappedValue = isEnabled ? max(1, source.wrappedValue ?? 20) : nil
            }
        )
    }

    private var maxHeatCyclesBinding: Binding<Int> {
        let source = $component.maxHeatCycles
        return Binding(
            get: { max(1, source.wrappedValue ?? 20) },
            set: { newValue in
                source.wrappedValue = max(1, min(200, newValue))
            }
        )
    }

    private var currentHeatCyclesBinding: Binding<Int> {
        let source = $component.currentHeatCycles
        return Binding(
            get: { max(0, source.wrappedValue) },
            set: { newValue in
                source.wrappedValue = max(0, min(500, newValue))
            }
        )
    }

    private func optionalTextBinding(_ source: Binding<String?>) -> Binding<String> {
        Binding(
            get: { source.wrappedValue ?? "" },
            set: { newValue in
                source.wrappedValue = newValue.isEmpty ? nil : newValue
            }
        )
    }

    // MARK: - Body

    var body: some View {
        let evaluation = WearEngine.evaluate(
            component: component,
            currentCounter: vehicle.currentCounter,
            usageUnit: vehicle.usageUnit
        )
        let projection = ProjectionEngine.project(
            vehicle: vehicle,
            component: component,
            evaluation: evaluation
        )
        let costHistory = ComponentHistoryHelper.costHistory(
            for: component.id,
            from: vehicle.serviceLogs
        )

        Form {
            wearHeaderSection(evaluation: evaluation, projection: projection)
            configurationSection
            if shouldShowTrackOrTireSection {
                trackAndTireSection
            }
            technicalSpecsSection
            costHistorySection(history: costHistory)

            Section {
                Button(role: .destructive) {
                    isShowingDeleteConfirm = true
                } label: {
                    Label(
                        L10n.string("vehicle.component.delete_button", language: activeLanguage),
                        systemImage: "trash"
                    )
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        .navigationTitle(resolvedNavigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.string("component.wear.edit_button", language: activeLanguage)) {
                    isShowingWearEditor = true
                }
            }
        }
        .onAppear {
            guard !didLoadIntervalText else { return }
            intervalText = component.usageInterval.map {
                NumberFieldText.format($0, language: activeLanguage)
            } ?? ""
            didLoadIntervalText = true
        }
        .sheet(isPresented: $isShowingWearEditor) {
            ComponentWearEditSheet(vehicle: vehicle, component: component)
        }
        .sensoryFeedback(.selection, trigger: pauseHapticToken)
        .sensoryFeedback(.success, trigger: copyHapticToken)
        .task(id: copyToken) {
            guard copyToken > 0 else { return }
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            copiedField = nil
        }
        .onDisappear {
            if modelContext.hasChanges {
                do {
                    try modelContext.save()
                    NotificationScheduler.triggerReschedule(
                        in: modelContext,
                        preferences: preferences,
                        language: activeLanguage
                    )
                } catch {
                    // Best-effort autosave on disappear; skip reschedule if save fails.
                }
            }
        }
        .alert(
            L10n.string("component.save_error.title", language: activeLanguage),
            isPresented: $isShowingSaveError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
        .alert(
            L10n.string("vehicle.component.delete_confirm_title", language: activeLanguage),
            isPresented: $isShowingDeleteConfirm
        ) {
            Button(
                L10n.string("common.delete", language: activeLanguage),
                role: .destructive
            ) {
                vehicle.components.removeAll { $0.id == component.id }
                modelContext.delete(component)
                do {
                    try modelContext.save()
                    NotificationScheduler.triggerReschedule(
                        in: modelContext,
                        preferences: preferences,
                        language: activeLanguage
                    )
                    dismiss()
                } catch {
                    saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
                    isShowingSaveError = true
                }
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(
                L10n.format(
                    "vehicle.component.delete_confirm_message",
                    language: activeLanguage,
                    resolvedNavigationTitle
                )
            )
        }
    }

    // MARK: - Section 1: Wear Status & Projection

    @ViewBuilder
    private func wearHeaderSection(
        evaluation: WearEvaluation,
        projection: ProjectionResult
    ) -> some View {
        Section {
            HStack(spacing: OverstintSpacing.md) {
                wearProgressRing(evaluation: evaluation)

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    HStack(alignment: .center, spacing: OverstintSpacing.xs) {
                        Text(resolvedNavigationTitle)
                            .font(.headline)
                            .lineLimit(2)
                        Spacer(minLength: OverstintSpacing.xs)
                        StatusBadge(status: evaluation.status, prefixLabel: component.name)
                    }

                    Text(dominantSummaryText(for: evaluation))
                        .font(.subheadline)
                        .foregroundStyle(evaluation.status == .overdue ? .red : .secondary)

                    let lastResetLabel = L10n.string("component.status.last_reset", language: activeLanguage)
                    let lastResetDateText = formattedDate(component.lastResetDate)
                    let lastResetCounterText = OverstintFormatters.counter(
                        component.lastResetCounter,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    )
                    let lastResetCaption = component.triggerMode == .timeOnly
                        ? "\(lastResetLabel): \(lastResetDateText)"
                        : "\(lastResetLabel): \(lastResetDateText) · \(lastResetCounterText)"
                    Text(lastResetCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, OverstintSpacing.xs)

            Button {
                isShowingWearEditor = true
            } label: {
                Label(
                    L10n.string("component.wear.edit_button", language: activeLanguage),
                    systemImage: "slider.horizontal.3"
                )
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            if component.triggerMode != .timeOnly {
                Button {
                    isShowingWearEditor = true
                } label: {
                    LabeledContent(
                        L10n.string("component.status.effective_usage", language: activeLanguage)
                    ) {
                        HStack(spacing: OverstintSpacing.xs) {
                            Text(
                                OverstintFormatters.counter(
                                    evaluation.effectiveUsage,
                                    unit: vehicle.usageUnit,
                                    language: activeLanguage
                                )
                            )
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .tint(.primary)
            }

            if component.triggerMode != .usageOnly {
                Button {
                    isShowingWearEditor = true
                } label: {
                    LabeledContent(
                        L10n.string("component.status.last_reset", language: activeLanguage)
                    ) {
                        HStack(spacing: OverstintSpacing.xs) {
                            Text(formattedDate(component.lastResetDate))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .tint(.primary)
            }

            if component.triggerMode != .timeOnly,
               component.isPaused || component.accumulatedUsageBeforePause > 0 {
                LabeledContent(
                    L10n.string("component.status.accumulated_before_pause", language: activeLanguage),
                    value: OverstintFormatters.counter(
                        component.accumulatedUsageBeforePause,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    )
                )
            }

            if component.triggerMode != .timeOnly,
               projection.hasReliableVelocity, let dailyVelocity = projection.dailyVelocity {
                let formattedVelocity = OverstintFormatters.counter(
                    dailyVelocity,
                    unit: vehicle.usageUnit,
                    language: activeLanguage
                )
                LabeledContent(
                    L10n.string("component.status.daily_velocity", language: activeLanguage),
                    value: L10n.format(
                        "component.status.daily_velocity_format",
                        language: activeLanguage,
                        formattedVelocity
                    )
                )
            }

            projectionStatusRows(evaluation: evaluation, projection: projection)

            Button(action: togglePause) {
                Label(
                    L10n.string(
                        component.isPaused ? "component.action.resume" : "component.action.pause",
                        language: activeLanguage
                    ),
                    systemImage: component.isPaused ? "play.circle.fill" : "pause.circle.fill"
                )
                .fontWeight(.semibold)
                .foregroundStyle(component.isPaused ? .green : .orange)
            }
            .accessibilityHint(
                L10n.string("accessibility.hint.toggle_component_pause", language: activeLanguage)
            )
        } header: {
            Text(L10n.string("component.status.section", language: activeLanguage))
        } footer: {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("component.wear.edit_footer", language: activeLanguage))
                Text(L10n.string("component.status.pause_hint", language: activeLanguage))
            }
        }
    }

    private func wearProgressRing(evaluation: WearEvaluation) -> some View {
        let clamped = min(1.0, max(0.0, evaluation.criticalIndex))
        let pctLabel: String = if evaluation.dominantTrigger == nil {
            "—"
        } else {
            max(0, evaluation.criticalIndex).formatted(
                .percent.precision(.fractionLength(0)).locale(locale)
            )
        }

        return ZStack {
            Circle()
                .stroke(evaluation.status.color.opacity(0.18), lineWidth: 8)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    evaluation.status.color,
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: evaluation.criticalIndex)

            VStack(spacing: 2) {
                Image(systemName: component.category.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(evaluation.status.color)
                    .accessibilityHidden(true)
                Text(pctLabel)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: progressRingSize, height: progressRingSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string(evaluation.status.localizationKey, language: activeLanguage))
        .accessibilityValue(pctLabel)
    }

    @ViewBuilder
    private func projectionStatusRows(
        evaluation: WearEvaluation,
        projection: ProjectionResult
    ) -> some View {
        if component.isPaused {
            noticeRow(
                systemImage: "pause.circle.fill",
                tint: .orange,
                text: L10n.string("component.status.paused_notice", language: activeLanguage)
            )
        } else if vehicle.isInSeasonalStorage {
            noticeRow(
                systemImage: "snowflake",
                tint: .blue,
                text: L10n.string("component.status.seasonal_storage_notice", language: activeLanguage)
            )
            if let earliestDueDate = projection.earliestDueDate {
                LabeledContent(
                    L10n.string("component.status.time_due", language: activeLanguage),
                    value: formattedDate(earliestDueDate)
                )
            }
        } else if let earliestDueDate = projection.earliestDueDate {
            LabeledContent {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(formattedDate(earliestDueDate))
                        .fontWeight(.semibold)
                    if let trigger = projection.dominantEstimatedTrigger {
                        Text(
                            L10n.string(
                                trigger == .time
                                    ? "component.status.due_trigger_time"
                                    : "component.status.due_trigger_usage",
                                language: activeLanguage
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            } label: {
                Text(L10n.string("component.status.estimated_due", language: activeLanguage))
            }

            if let timeDueDate = evaluation.timeDueDate,
               projection.dominantEstimatedTrigger != .time {
                LabeledContent(
                    L10n.string("component.status.time_due", language: activeLanguage),
                    value: formattedDate(timeDueDate)
                )
            }
        } else if component.triggerMode != .timeOnly,
                  component.usageInterval != nil,
                  !projection.hasReliableVelocity {
            noticeRow(
                systemImage: "chart.line.uptrend.xyaxis",
                tint: .secondary,
                text: L10n.string("component.status.insufficient_velocity", language: activeLanguage)
            )
        }
    }

    private func noticeRow(systemImage: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: OverstintSpacing.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .font(.subheadline)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    // MARK: - Section 2: Trigger & Interval Configuration

    private var configurationSection: some View {
        Section {
            LabeledContent(L10n.string("component.config.name", language: activeLanguage)) {
                TextField(
                    L10n.string("component.config.name_placeholder", language: activeLanguage),
                    text: $component.name
                )
                .multilineTextAlignment(.trailing)
            }

            Picker(
                L10n.string("component.config.category", language: activeLanguage),
                selection: $component.category
            ) {
                ForEach(ComponentCategory.allCases, id: \.self) { category in
                    Text(L10n.string(category.localizationKey, language: activeLanguage))
                        .tag(category)
                }
            }

            Picker(
                L10n.string("component.config.trigger_mode", language: activeLanguage),
                selection: $component.triggerMode
            ) {
                ForEach(TriggerMode.allCases, id: \.self) { mode in
                    Text(L10n.string(mode.localizationKey, language: activeLanguage))
                        .tag(mode)
                }
            }

            if component.triggerMode != .timeOnly {
                HStack(spacing: OverstintSpacing.sm) {
                    Text(L10n.string("component.config.usage_interval", language: activeLanguage))
                    Spacer()
                    TextField(
                        L10n.string("component.config.usage_interval_placeholder", language: activeLanguage),
                        text: intervalTextBinding
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    Text(L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                        .foregroundStyle(.secondary)
                }
            }

            if component.triggerMode != .usageOnly {
                Toggle(
                    L10n.string("component.config.time_interval_toggle", language: activeLanguage),
                    isOn: hasTimeIntervalBinding
                )

                if let months = component.timeIntervalMonths {
                    Stepper(value: timeIntervalMonthsBinding, in: 1...120) {
                        HStack {
                            Text(L10n.string("component.config.time_interval", language: activeLanguage))
                            Spacer()
                            Text(
                                L10n.format(
                                    "component.config.months_format",
                                    language: activeLanguage,
                                    Int64(months)
                                )
                            )
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                HStack {
                    Text(L10n.string("component.config.warning_threshold", language: activeLanguage))
                    Spacer()
                    Text(
                        clampedWarningThreshold.formatted(
                            .percent.precision(.fractionLength(0)).locale(locale)
                        )
                    )
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
                Slider(value: warningThresholdBinding, in: 0.70...0.95, step: 0.05)
                    .accessibilityLabel(
                        L10n.string("component.config.warning_threshold", language: activeLanguage)
                    )
                    .accessibilityValue(
                        clampedWarningThreshold.formatted(
                            .percent.precision(.fractionLength(0)).locale(locale)
                        )
                    )
            }

            Toggle(
                L10n.string("component.config.is_active", language: activeLanguage),
                isOn: $component.isActive
            )
        } header: {
            Text(L10n.string("component.config.section", language: activeLanguage))
        } footer: {
            Text(L10n.string("component.config.is_active_hint", language: activeLanguage))
        }
    }

    // MARK: - Section 3: Track & Tire Telemetry

    private var trackAndTireSection: some View {
        Section {
            Stepper(value: trackMultiplierBinding, in: 1.0...8.0, step: 0.5) {
                HStack {
                    Text(L10n.string("component.track.wear_multiplier", language: activeLanguage))
                    Spacer()
                    let multiplierValue = min(8.0, max(1.0, component.trackWearMultiplier))
                    let formatted = multiplierValue.formatted(
                        .number.precision(.fractionLength(0...1)).locale(locale)
                    )
                    Text(L10n.format("badge.track_multiplier_format", language: activeLanguage, formatted))
                        .foregroundStyle(.purple)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }

            LabeledContent(L10n.string("component.track.bonus_usage", language: activeLanguage)) {
                OverstintPillBadge(
                    verbatim: OverstintFormatters.counter(
                        component.trackWearBonusUsage,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    ),
                    systemImage: "flag.checkered",
                    tint: .purple
                )
            }

            Toggle(
                L10n.string("component.track.heat_cycles_toggle", language: activeLanguage),
                isOn: hasMaxHeatCyclesBinding
            )

            if let maxCycles = component.maxHeatCycles {
                Stepper(value: maxHeatCyclesBinding, in: 1...200) {
                    HStack {
                        Text(L10n.string("component.track.max_heat_cycles", language: activeLanguage))
                        Spacer()
                        Text(
                            L10n.format(
                                "component.track.heat_cycles_count_format",
                                language: activeLanguage,
                                Int64(maxCycles)
                            )
                        )
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    }
                }
            }

            Stepper(value: currentHeatCyclesBinding, in: 0...500) {
                HStack {
                    Text(L10n.string("component.track.current_heat_cycles", language: activeLanguage))
                    Spacer()
                    Text(
                        L10n.format(
                            "component.track.heat_cycles_count_format",
                            language: activeLanguage,
                            Int64(max(0, component.currentHeatCycles))
                        )
                    )
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }

            LabeledContent(L10n.string("component.track.tire_compound", language: activeLanguage)) {
                TextField(
                    L10n.string("component.track.tire_compound_placeholder", language: activeLanguage),
                    text: optionalTextBinding($component.tireCompound)
                )
                .multilineTextAlignment(.trailing)
            }

            Toggle(
                L10n.string("component.track.uses_tire_warmers", language: activeLanguage),
                isOn: $component.usesTireWarmers
            )

            Picker(
                L10n.string("component.track.dominant_wear_side", language: activeLanguage),
                selection: $component.dominantWearSide
            ) {
                Text(L10n.string("common.none", language: activeLanguage))
                    .tag(TireWearSide?.none)
                ForEach(TireWearSide.allCases, id: \.self) { side in
                    Text(L10n.string(side.localizationKey, language: activeLanguage))
                        .tag(Optional(side))
                }
            }
        } header: {
            Text(L10n.string("component.track.section", language: activeLanguage))
        } footer: {
            Text(L10n.string("component.track.bonus_usage_note", language: activeLanguage))
        }
    }

    // MARK: - Section 4: Technical Specs, Part Numbers & Purchase Link

    private var technicalSpecsSection: some View {
        Section(L10n.string("component.specs.section", language: activeLanguage)) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("component.specs.part_number", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: OverstintSpacing.sm) {
                    TextField(
                        L10n.string("component.specs.part_number_placeholder", language: activeLanguage),
                        text: optionalTextBinding($component.partNumber)
                    )
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.characters)

                    copyButton(for: .partNumber, value: trimmedPartNumber)
                }
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("component.specs.technical_spec", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: OverstintSpacing.sm) {
                    TextField(
                        L10n.string("component.specs.technical_spec_placeholder", language: activeLanguage),
                        text: optionalTextBinding($component.technicalSpec)
                    )
                    .autocorrectionDisabled(true)

                    copyButton(for: .technicalSpec, value: trimmedTechnicalSpec)
                }
            }
            .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("component.specs.purchase_url", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    L10n.string("component.specs.purchase_url_placeholder", language: activeLanguage),
                    text: optionalTextBinding($component.purchaseURL)
                )
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

                if let url = validPurchaseURL {
                    Link(destination: url) {
                        Label(
                            L10n.string("component.specs.open_link", language: activeLanguage),
                            systemImage: "arrow.up.right.square"
                        )
                        .font(.subheadline.weight(.medium))
                    }
                    .padding(.top, 2)
                } else if trimmedPurchaseURL != nil {
                    Text(L10n.string("component.specs.invalid_url_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func copyButton(for field: CopiedField, value: String?) -> some View {
        let isCopied = copiedField == field
        return Button {
            guard let value else { return }
            UIPasteboard.general.string = value
            copiedField = field
            copyToken += 1
            copyHapticToken += 1
        } label: {
            Label(
                L10n.string(
                    isCopied ? "component.specs.copied" : "component.specs.copy",
                    language: activeLanguage
                ),
                systemImage: isCopied ? "checkmark" : "doc.on.doc"
            )
            .font(.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(isCopied ? .green : .accentColor)
        .disabled(value == nil)
    }

    // MARK: - Section 5: Automatic Last Cost Paid History

    @ViewBuilder
    private func costHistorySection(history: [ComponentCostHistoryEntry]) -> some View {
        Section(L10n.string("component.cost_history.section", language: activeLanguage)) {
            if !history.isEmpty {
                // Checks stay listed, but only a replacement is the Last Cost Paid.
                let latest = history.first { !$0.isCheckOnly }
                if let latest {
                    lastCostPaidCard(latest)
                }

                let priorEntries = history.filter { $0.id != latest?.id }
                if !priorEntries.isEmpty {
                    if latest != nil {
                        Text(L10n.string("component.cost_history.prior_services", language: activeLanguage))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    ForEach(priorEntries) { entry in
                        historyEntryRow(entry)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Label(
                        L10n.string("component.cost_history.empty_title", language: activeLanguage),
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                    Text(L10n.string("component.cost_history.empty_message", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
            }
        }
    }

    private func lastCostPaidCard(_ entry: ComponentCostHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                OverstintPillBadge(
                    titleKey: "component.cost_history.latest_badge",
                    systemImage: "banknote.fill",
                    tint: .blue
                )
                Spacer()
                Text(
                    OverstintFormatters.currency(
                        entry.totalCost,
                        currencyCode: effectiveCurrencyCode,
                        locale: locale
                    )
                )
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            HStack(alignment: .firstTextBaseline, spacing: OverstintSpacing.sm) {
                Text(entry.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: OverstintSpacing.xs)
                OverstintPillBadge(
                    titleKey: entry.category.localizationKey,
                    systemImage: entry.category.systemImage,
                    tint: entry.category.color
                )
            }

            let entryDateText = formattedDate(entry.date)
            let entryCounterText = OverstintFormatters.counter(
                entry.counterAtService,
                unit: vehicle.usageUnit,
                language: activeLanguage
            )
            Text("\(entryDateText) · \(entryCounterText)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if let text = replacementText(for: entry) {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(performerLine(for: entry))
                .font(.caption)
                .foregroundStyle(.secondary)

            partsAndLaborRow(
                partsCost: entry.partsCost,
                laborCost: entry.laborCost,
                font: .caption
            )
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    private func historyEntryRow(_ entry: ComponentCostHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Spacer()
                Text(
                    OverstintFormatters.currency(
                        entry.totalCost,
                        currencyCode: effectiveCurrencyCode,
                        locale: locale
                    )
                )
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }

            let rowDateText = formattedDate(entry.date)
            let rowCounterText = OverstintFormatters.counter(
                entry.counterAtService,
                unit: vehicle.usageUnit,
                language: activeLanguage
            )
            let rowPerformerText = performerLine(for: entry)
            Text("\(rowDateText) · \(rowCounterText) · \(rowPerformerText)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let text = replacementText(for: entry) {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            partsAndLaborRow(
                partsCost: entry.partsCost,
                laborCost: entry.laborCost,
                font: .caption2
            )
        }
        .padding(.vertical, 2)
    }

    private func partsAndLaborRow(
        partsCost: Double,
        laborCost: Double,
        font: Font
    ) -> some View {
        let partsLabel = L10n.string("component.cost_history.parts_label", language: activeLanguage)
        let laborLabel = L10n.string("component.cost_history.labor_label", language: activeLanguage)
        let partsText = OverstintFormatters.currency(
            partsCost,
            currencyCode: effectiveCurrencyCode,
            locale: locale
        )
        let laborText = OverstintFormatters.currency(
            laborCost,
            currencyCode: effectiveCurrencyCode,
            locale: locale
        )
        return HStack(spacing: OverstintSpacing.md) {
            Text("\(partsLabel): \(partsText)")
            Text("\(laborLabel): \(laborText)")
        }
        .font(font.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    // MARK: - Helpers & Actions

    private func dominantSummaryText(for evaluation: WearEvaluation) -> String {
        if let summary = evaluation.dominantTriggerSummary(language: activeLanguage) {
            return summary
        }
        if evaluation.status == .paused {
            return L10n.string("wear.row.tracking_paused", language: activeLanguage)
        }
        return L10n.string("wear.row.no_interval", language: activeLanguage)
    }

    private func replacementText(for entry: ComponentCostHistoryEntry) -> String? {
        var parts: [String] = []
        if component.triggerMode != .timeOnly, let usage = entry.usageAtReplacement {
            parts.append(OverstintFormatters.counter(usage, unit: vehicle.usageUnit, language: activeLanguage))
        }
        if let wear = entry.wearAtReplacement {
            parts.append(max(0, wear).formatted(.percent.precision(.fractionLength(0)).locale(locale)))
        }
        guard !parts.isEmpty else { return nil }
        return L10n.format(
            entry.isCheckOnly ? "component.cost_history.checked_at_format" : "component.cost_history.replaced_at_format",
            language: activeLanguage,
            parts.joined(separator: " · ")
        )
    }

    private func performerLine(for entry: ComponentCostHistoryEntry) -> String {
        let performer = L10n.string(entry.performedBy.localizationKey, language: activeLanguage)
        if let workshop = normalizedNonEmpty(entry.workshopName) {
            return "\(performer) · \(workshop)"
        }
        return performer
    }

    private func togglePause() {
        if component.isPaused {
            WearEngine.resume(component: component, currentCounter: vehicle.currentCounter)
        } else {
            WearEngine.pause(component: component, currentCounter: vehicle.currentCounter)
        }
        if saveChanges() {
            pauseHapticToken += 1
        }
    }

    @discardableResult
    private func saveChanges() -> Bool {
        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            return true
        } catch {
            saveErrorMessage = L10n.string("component.save_error.message", language: activeLanguage)
            isShowingSaveError = true
            return false
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted)
                .locale(locale)
        )
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
