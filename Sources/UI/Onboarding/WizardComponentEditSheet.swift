import SwiftUI

// MARK: - Sheet item

/// Item driving the single edit/add sheet of wizard step 2.
struct WizardComponentSheetItem: Identifiable {
    let id = UUID()
    let draft: WizardComponentDraft
    let isNew: Bool
}

// MARK: - Compact row

/// One compact row of wizard step 2: tap the text to edit, use the switch to include or exclude.
struct WizardComponentRow: View {
    @Binding var draft: WizardComponentDraft
    let summary: String
    let onEdit: @MainActor () -> Void
    let onChanged: @MainActor () -> Void

    private var includedBinding: Binding<Bool> {
        Binding(
            get: { draft.isIncluded },
            set: { newValue in
                draft.isIncluded = newValue
                onChanged()
            }
        )
    }

    var body: some View {
        HStack(spacing: OverstintSpacing.sm) {
            Button(action: onEdit) {
                HStack(spacing: OverstintSpacing.sm) {
                    Image(systemName: draft.category.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(draft.isIncluded ? Color.accentColor : .secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill((draft.isIncluded ? Color.accentColor : .secondary).opacity(0.14))
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(draft.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: includedBinding)
                .labelsHidden()
                .accessibilityLabel(draft.name)
        }
        .opacity(draft.isIncluded ? 1 : 0.6)
    }
}

// MARK: - Edit sheet

/// Edit and add sheet of a wizard component, including its current wear.
struct WizardComponentEditSheet: View {
    let isNew: Bool
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let vehicleCounter: Double
    let ageStart: Date?
    let showsAgeNote: Bool
    let onDelete: (@MainActor (UUID) -> Void)?
    let onSave: @MainActor (WizardComponentDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var working: WizardComponentDraft
    @State private var intervalText = ""
    @State private var usedText = ""
    @State private var didLoad = false
    @State private var isConfirmingDelete = false

    init(
        draft: WizardComponentDraft,
        isNew: Bool,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        vehicleCounter: Double,
        ageStart: Date?,
        showsAgeNote: Bool,
        onDelete: (@MainActor (UUID) -> Void)? = nil,
        onSave: @escaping @MainActor (WizardComponentDraft) -> Void
    ) {
        _working = State(initialValue: draft)
        self.isNew = isNew
        self.trackUsageMode = trackUsageMode
        self.usageUnit = usageUnit
        self.vehicleCounter = vehicleCounter
        self.ageStart = ageStart
        self.showsAgeNote = showsAgeNote
        self.onDelete = onDelete
        self.onSave = onSave
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedName: String {
        working.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var unitLabel: String {
        L10n.string(usageUnit.shortUnitLocalizationKey, language: activeLanguage)
    }

    // MARK: Number helpers

    private func parse(_ text: String) -> Double? {
        NumberFieldText.parse(text, language: activeLanguage)
    }

    private func format(_ value: Double) -> String {
        NumberFieldText.format(value, language: activeLanguage)
    }

    private func refreshUsedText() {
        usedText = format(working.resolvedUsedSinceService(vehicleCounter: vehicleCounter))
    }

    // MARK: Bindings

    private var intervalBinding: Binding<String> {
        Binding(
            get: { intervalText },
            set: { newText in
                intervalText = newText
                if let value = parse(newText), value.isFinite, value > 0 {
                    working.usageInterval = value
                } else {
                    working.usageInterval = nil
                }
                if working.usedSinceService == nil {
                    refreshUsedText()
                }
            }
        )
    }

    private var usedBinding: Binding<String> {
        Binding(
            get: { usedText },
            set: { newText in
                guard newText != usedText else { return }
                usedText = newText
                working.applyUsedText(newText, language: activeLanguage)
            }
        )
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: {
                working.resolvedLastServiceDate(ageStart: ageStart, referenceDate: .now, calendar: .current)
            },
            set: { newValue in
                working.lastServiceDate = newValue
            }
        )
    }

    private var monthsBinding: Binding<Int> {
        Binding(
            get: { working.timeIntervalMonths ?? 12 },
            set: { working.timeIntervalMonths = max(1, $0) }
        )
    }

    private var heatCycleTrackingBinding: Binding<Bool> {
        Binding(
            get: { working.maxHeatCycles != nil },
            set: { isEnabled in
                working.maxHeatCycles = isEnabled ? (working.maxHeatCycles ?? 16) : nil
                if !isEnabled {
                    working.currentHeatCycles = 0
                }
            }
        )
    }

    private var maxHeatCyclesBinding: Binding<Int> {
        Binding(
            get: { working.maxHeatCycles ?? 16 },
            set: { working.maxHeatCycles = max(1, $0) }
        )
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Form {
                detailsSection
                intervalsSection
                if trackUsageMode != .roadOnly {
                    trackSection
                }
                wearSection
                if !isNew && onDelete != nil {
                    Section {
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label(
                                L10n.string("vehicle.component.delete_button", language: activeLanguage),
                                systemImage: "trash"
                            )
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                }
            }
            .confirmationDialog(
                L10n.format(
                    "wizard.maintenance.delete_confirm_title_format",
                    language: activeLanguage,
                    trimmedName.isEmpty ? working.name : trimmedName
                ),
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button(L10n.string("common.delete", language: activeLanguage), role: .destructive) {
                    onDelete?(working.id)
                    dismiss()
                }
                Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(L10n.string("wizard.maintenance.delete_confirm_message", language: activeLanguage))
            }
            .navigationTitle(
                L10n.string(
                    isNew ? "wizard.maintenance.add_custom" : "wizard.maintenance.edit_title",
                    language: activeLanguage
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        save()
                    }
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                if let interval = working.usageInterval {
                    intervalText = format(interval)
                }
                refreshUsedText()
            }
            .onChange(of: working.triggerMode) { _, _ in
                if working.usedSinceService == nil {
                    refreshUsedText()
                }
            }
            .onChange(of: working.category) { _, newCategory in
                if trimmedName.isEmpty {
                    working.name = L10n.string(newCategory.localizationKey, language: activeLanguage)
                }
            }
        }
    }

    private func save() {
        var result = working
        result.name = trimmedName.isEmpty
            ? L10n.string(result.category.localizationKey, language: activeLanguage)
            : trimmedName
        if trackUsageMode == .roadOnly {
            result.maxHeatCycles = nil
            result.currentHeatCycles = 0
        }
        if trackUsageMode != .mixedRoadAndTrack {
            result.trackWearMultiplier = 1.0
        }
        if trackUsageMode == .roadOnly || !TrackEngine.isTireComponentCategory(result.category) {
            result.usesTireWarmers = false
        }
        onSave(result)
        dismiss()
    }

    // MARK: Sections

    private var detailsSection: some View {
        Section(L10n.string("wizard.maintenance.custom.details_section", language: activeLanguage)) {
            Picker(
                L10n.string("wizard.maintenance.custom.category", language: activeLanguage),
                selection: $working.category
            ) {
                ForEach(ComponentCategory.allCases, id: \.self) { item in
                    Text(L10n.string(item.localizationKey, language: activeLanguage))
                        .tag(item)
                }
            }

            LabeledContent(L10n.string("component.config.name", language: activeLanguage)) {
                TextField(
                    L10n.string("component.config.name_placeholder", language: activeLanguage),
                    text: $working.name
                )
                .multilineTextAlignment(.trailing)
            }

            LabeledContent(L10n.string("component.specs.part_number", language: activeLanguage)) {
                TextField(
                    L10n.string("component.specs.part_number_placeholder", language: activeLanguage),
                    text: $working.partNumber
                )
                .multilineTextAlignment(.trailing)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("component.specs.technical_spec", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(
                    L10n.string("component.specs.technical_spec_placeholder", language: activeLanguage),
                    text: $working.technicalSpec
                )
                .accessibilityLabel(L10n.string("component.specs.technical_spec", language: activeLanguage))
            }
        }
    }

    private var intervalsSection: some View {
        Section(L10n.string("wizard.maintenance.custom.intervals_section", language: activeLanguage)) {
            Picker(
                L10n.string("wizard.maintenance.trigger_mode", language: activeLanguage),
                selection: $working.triggerMode
            ) {
                ForEach(TriggerMode.allCases, id: \.self) { mode in
                    Text(L10n.string(mode.localizationKey, language: activeLanguage))
                        .tag(mode)
                }
            }

            if working.triggerMode != .timeOnly {
                HStack {
                    Text(L10n.string("wizard.maintenance.usage_interval", language: activeLanguage))
                    Spacer()
                    TextField("0", text: intervalBinding)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    Text(unitLabel)
                        .foregroundStyle(.secondary)
                }
            }

            if working.triggerMode != .usageOnly {
                Stepper(value: monthsBinding, in: 1...120) {
                    HStack {
                        Text(L10n.string("wizard.maintenance.time_interval", language: activeLanguage))
                        Spacer()
                        Text(
                            L10n.format(
                                "wizard.maintenance.months_format",
                                language: activeLanguage,
                                Int64(working.timeIntervalMonths ?? 12)
                            )
                        )
                        .foregroundStyle(.secondary)
                    }
                }
            }

            Toggle(isOn: $working.isPaused) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("wizard.maintenance.pause_component", language: activeLanguage))
                    if TrackEngine.isTireComponentCategory(working.category) {
                        Text(L10n.string("wizard.maintenance.pause_tire_hint", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var trackSection: some View {
        Section(L10n.string("wizard.maintenance.custom.track_section", language: activeLanguage)) {
            if trackUsageMode == .mixedRoadAndTrack {
                Stepper(value: $working.trackWearMultiplier, in: 1.0...8.0, step: 0.5) {
                    HStack {
                        Text(L10n.string("wizard.maintenance.track_multiplier", language: activeLanguage))
                        Spacer()
                        Text(
                            OverstintFormatters.multiplier(
                                working.trackWearMultiplier,
                                locale: locale,
                                language: activeLanguage
                            )
                        )
                        .foregroundStyle(.purple)
                    }
                }
            }

            Toggle(
                L10n.string("wizard.maintenance.track_heat_cycles_toggle", language: activeLanguage),
                isOn: heatCycleTrackingBinding
            )

            if working.maxHeatCycles != nil {
                Stepper(value: maxHeatCyclesBinding, in: 1...100) {
                    HStack {
                        Text(L10n.string("wizard.maintenance.max_heat_cycles", language: activeLanguage))
                        Spacer()
                        Text("\(working.maxHeatCycles ?? 16)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if TrackEngine.isTireComponentCategory(working.category) {
                Toggle(
                    L10n.string("wizard.maintenance.uses_tire_warmers", language: activeLanguage),
                    isOn: $working.usesTireWarmers
                )
            }
        }
    }

    private var wearSection: some View {
        Section {
            if working.triggerMode != .timeOnly {
                HStack {
                    Text(L10n.string("component.status.effective_usage", language: activeLanguage))
                    Spacer()
                    TextField("0", text: usedBinding)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    Text(unitLabel)
                        .foregroundStyle(.secondary)
                }
            }

            if working.triggerMode != .usageOnly {
                DatePicker(
                    L10n.string("component.status.last_reset", language: activeLanguage),
                    selection: dateBinding,
                    in: ...Date.now,
                    displayedComponents: .date
                )
            }

            if working.tracksHeatCycles(trackUsageMode: trackUsageMode) {
                Stepper(value: $working.currentHeatCycles, in: 0...500) {
                    HStack {
                        Text(L10n.string("component.track.current_heat_cycles", language: activeLanguage))
                        Spacer()
                        Text("\(working.currentHeatCycles)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            previewRow

            if working.hasManualWear {
                Button(L10n.string("wizard.maintenance.use_automatic", language: activeLanguage)) {
                    working.usedSinceService = nil
                    working.lastServiceDate = nil
                    refreshUsedText()
                }
            }
        } header: {
            Text(L10n.string("component.wear.state_section", language: activeLanguage))
        } footer: {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("wizard.maintenance.automatic_value_note", language: activeLanguage))
                if showsAgeNote && working.triggerMode != .usageOnly {
                    Text(L10n.string("wizard.maintenance.age_unknown_note", language: activeLanguage))
                }
            }
        }
    }

    private var previewRow: some View {
        let evaluation = working.evaluation(
            vehicleCounter: vehicleCounter,
            ageStart: ageStart,
            trackUsageMode: trackUsageMode,
            usageUnit: usageUnit
        )
        let percent = OverstintFormatters.percent(evaluation.criticalIndex, locale: locale)
        return HStack {
            Text(L10n.format("component.wear.preview_format", language: activeLanguage, percent))
            Spacer()
            StatusBadge(status: evaluation.status, prefixLabel: working.name)
        }
    }
}
