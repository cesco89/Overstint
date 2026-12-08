import SwiftData
import SwiftUI

// MARK: - Add Component Sheet

/// Modal form creating a new `MaintenanceComponent` on an existing `Vehicle`.
struct AddComponentSheet: View {
    let vehicle: Vehicle
    /// When set, saving hands an unsaved component (no vehicle, not inserted) to the caller instead of persisting it.
    var onCreateDraft: (@MainActor (MaintenanceComponent) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var category: ComponentCategory = .custom
    @State private var name: String = ""
    @State private var hasManuallyEditedName: Bool = false
    @State private var triggerMode: TriggerMode = .bothFirstWins
    @State private var usageInterval: Double? = 10_000
    @State private var usageIntervalText: String = ""
    @State private var usedTextOverride: String? = nil
    @State private var initialWearUsed: Double? = nil
    @State private var isNewComponent: Bool = true
    @State private var typedLastServiceDate: Date? = nil
    @State private var currentHeatCycles: Int = 0
    @State private var hasTimeInterval: Bool = true
    @State private var timeIntervalMonths: Int = 12
    @State private var warningThresholdPct: Double = 0.85
    @State private var partNumber: String = ""
    @State private var technicalSpec: String = ""
    @State private var purchaseURL: String = ""

    @State private var trackWearMultiplier: Double = 1.0
    @State private var trackHeatCyclesEnabled: Bool = false
    @State private var maxHeatCycles: Int = 16
    @State private var usesTireWarmers: Bool = false

    @State private var hasInitializedDefaults: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { name },
            set: { newValue in
                hasManuallyEditedName = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                name = newValue
            }
        )
    }

    private var warningThresholdBinding: Binding<Double> {
        Binding(
            get: { min(0.95, max(0.70, warningThresholdPct)) },
            set: { newValue in
                let clamped = min(0.95, max(0.70, newValue))
                warningThresholdPct = (clamped * 100.0).rounded() / 100.0
            }
        )
    }

    private var trackMultiplierBinding: Binding<Double> {
        Binding(
            get: { min(8.0, max(1.0, trackWearMultiplier)) },
            set: { newValue in
                let clamped = min(8.0, max(1.0, newValue))
                trackWearMultiplier = (clamped * 2.0).rounded() / 2.0
            }
        )
    }

    private var ageStart: Date? {
        ComponentWearBaseline.ageStart(
            trackUsageMode: vehicle.trackUsageMode,
            registrationDate: vehicle.registrationDate,
            purchaseDate: vehicle.purchaseDate
        )
    }

    private var resolvedUsageInterval: Double? {
        triggerMode == .timeOnly
            ? nil
            : usageInterval.flatMap { $0 > 0 ? $0 : nil }
    }

    private var resolvedTimeMonths: Int? {
        (triggerMode == .usageOnly || !hasTimeInterval)
            ? nil
            : max(1, timeIntervalMonths)
    }

    private var previewState: ComponentWearState {
        ComponentWearBaseline.initialState(
            isNew: isNewComponent,
            typedUsed: initialWearUsed,
            typedLastServiceDate: typedLastServiceDate,
            vehicleCounter: vehicle.currentCounter,
            usageInterval: resolvedUsageInterval,
            timeIntervalMonths: resolvedTimeMonths,
            triggerMode: triggerMode,
            ageStart: ageStart
        )
    }

    private var intervalTextBinding: Binding<String> {
        Binding(
            get: { usageIntervalText },
            set: { newText in
                usageIntervalText = newText
                usageInterval = NumberFieldText.parse(newText, language: activeLanguage)
                if initialWearUsed == nil { usedTextOverride = nil }
            }
        )
    }

    private var calculatedUsed: Double {
        if let initialWearUsed { return initialWearUsed }
        let state = previewState
        return max(0, vehicle.currentCounter - state.lastResetCounter) + state.accumulatedUsageBeforePause
    }

    private var usedTextBinding: Binding<String> {
        Binding(
            get: {
                usedTextOverride ?? NumberFieldText.format(calculatedUsed, language: activeLanguage)
            },
            set: { newText in
                usedTextOverride = newText
                if newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    initialWearUsed = nil
                } else if let value = NumberFieldText.parse(newText, language: activeLanguage) {
                    initialWearUsed = value
                }
            }
        )
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { typedLastServiceDate ?? previewState.lastResetDate },
            set: { typedLastServiceDate = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.string("vehicle.component_add.details_section", language: activeLanguage)) {
                    Picker(
                        L10n.string("component.config.category", language: activeLanguage),
                        selection: $category
                    ) {
                        ForEach(ComponentCategory.allCases, id: \.self) { item in
                            Text(L10n.string(item.localizationKey, language: activeLanguage))
                                .tag(item)
                        }
                    }

                    LabeledContent(L10n.string("component.config.name", language: activeLanguage)) {
                        TextField(
                            L10n.string("component.config.name_placeholder", language: activeLanguage),
                            text: nameBinding
                        )
                        .multilineTextAlignment(.trailing)
                    }
                }

                Section(L10n.string("vehicle.component_add.intervals_section", language: activeLanguage)) {
                    Picker(
                        L10n.string("component.config.trigger_mode", language: activeLanguage),
                        selection: $triggerMode
                    ) {
                        ForEach(TriggerMode.allCases, id: \.self) { mode in
                            Text(L10n.string(mode.localizationKey, language: activeLanguage))
                                .tag(mode)
                        }
                    }

                    if triggerMode != .timeOnly {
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

                    if triggerMode != .usageOnly {
                        Toggle(
                            L10n.string("component.config.time_interval_toggle", language: activeLanguage),
                            isOn: $hasTimeInterval
                        )

                        if hasTimeInterval {
                            Stepper(value: $timeIntervalMonths, in: 1...120) {
                                HStack {
                                    Text(L10n.string("component.config.time_interval", language: activeLanguage))
                                    Spacer()
                                    Text(
                                        L10n.format(
                                            "component.config.months_format",
                                            language: activeLanguage,
                                            Int64(timeIntervalMonths)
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
                            Text(OverstintFormatters.percent(warningThresholdPct, locale: locale))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        }
                        Slider(value: warningThresholdBinding, in: 0.70...0.95, step: 0.05)
                    }
                }

                Section {
                    Picker(
                        L10n.string("vehicle.component_add.condition", language: activeLanguage),
                        selection: $isNewComponent
                    ) {
                        Text(L10n.string("vehicle.component_add.condition_new", language: activeLanguage))
                            .tag(true)
                        Text(L10n.string("vehicle.component_add.condition_in_use", language: activeLanguage))
                            .tag(false)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: isNewComponent) { _, _ in
                        initialWearUsed = nil
                        usedTextOverride = nil
                        typedLastServiceDate = nil
                    }

                    if triggerMode != .timeOnly {
                        HStack(spacing: OverstintSpacing.sm) {
                            Text(L10n.string("component.status.effective_usage", language: activeLanguage))
                            Spacer()
                            TextField(
                                "0",
                                text: usedTextBinding
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()

                            Text(L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if triggerMode != .usageOnly && hasTimeInterval {
                        DatePicker(
                            L10n.string("component.status.last_reset", language: activeLanguage),
                            selection: dateBinding,
                            in: ...Date.now,
                            displayedComponents: .date
                        )
                    }

                    if vehicle.trackUsageMode != .roadOnly && trackHeatCyclesEnabled {
                        Stepper(value: $currentHeatCycles, in: 0...500) {
                            HStack {
                                Text(L10n.string("component.track.current_heat_cycles", language: activeLanguage))
                                Spacer()
                                Text(
                                    L10n.format(
                                        "component.track.heat_cycles_count_format",
                                        language: activeLanguage,
                                        Int64(currentHeatCycles)
                                    )
                                )
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }
                        }
                    }
                } header: {
                    Text(L10n.string("component.wear.state_section", language: activeLanguage))
                } footer: {
                    if !isNewComponent {
                        Text(L10n.string("vehicle.component_add.in_use_note", language: activeLanguage))
                    }
                }

                if vehicle.trackUsageMode != .roadOnly {
                    Section(L10n.string("vehicle.component_add.track_section", language: activeLanguage)) {
                        Stepper(value: trackMultiplierBinding, in: 1.0...8.0, step: 0.5) {
                            HStack {
                                Text(L10n.string("component.track.wear_multiplier", language: activeLanguage))
                                Spacer()
                                Text(OverstintFormatters.multiplier(trackWearMultiplier, locale: locale, language: activeLanguage))
                                    .foregroundStyle(.purple)
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                        }

                        Toggle(
                            L10n.string("component.track.heat_cycles_toggle", language: activeLanguage),
                            isOn: $trackHeatCyclesEnabled
                        )

                        if trackHeatCyclesEnabled {
                            Stepper(value: $maxHeatCycles, in: 1...200) {
                                HStack {
                                    Text(L10n.string("component.track.max_heat_cycles", language: activeLanguage))
                                    Spacer()
                                    Text(
                                        L10n.format(
                                            "component.track.heat_cycles_count_format",
                                            language: activeLanguage,
                                            Int64(maxHeatCycles)
                                        )
                                    )
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                }
                            }
                        }

                        if TrackEngine.isTireComponentCategory(category) {
                            Toggle(
                                L10n.string("component.track.uses_tire_warmers", language: activeLanguage),
                                isOn: $usesTireWarmers
                            )
                        }
                    }
                }

                Section(L10n.string("vehicle.component_add.specs_section", language: activeLanguage)) {
                    LabeledContent(L10n.string("component.specs.part_number", language: activeLanguage)) {
                        TextField(
                            L10n.string("component.specs.part_number_placeholder", language: activeLanguage),
                            text: $partNumber
                        )
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    }

                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        Text(L10n.string("component.specs.technical_spec", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField(
                            L10n.string("component.specs.technical_spec_placeholder", language: activeLanguage),
                            text: $technicalSpec
                        )
                        .autocorrectionDisabled()
                        .accessibilityLabel(L10n.string("component.specs.technical_spec", language: activeLanguage))
                    }

                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        Text(L10n.string("component.specs.purchase_url", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField(
                            L10n.string("component.specs.purchase_url_placeholder", language: activeLanguage),
                            text: $purchaseURL
                        )
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel(L10n.string("component.specs.purchase_url", language: activeLanguage))
                    }
                }
            }
            .navigationTitle(L10n.string("vehicle.component_add.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        saveComponent()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                guard !hasInitializedDefaults else { return }
                hasInitializedDefaults = true
                usageInterval = defaultUsageInterval(for: vehicle.usageUnit)
                usageIntervalText = usageInterval.map { NumberFieldText.format($0, language: activeLanguage) } ?? ""
            }
            .onChange(of: triggerMode) { _, _ in
                if initialWearUsed == nil { usedTextOverride = nil }
            }
            .onChange(of: category) { _, newCategory in
                if !hasManuallyEditedName && newCategory != .custom {
                    name = L10n.string(newCategory.localizationKey, language: activeLanguage)
                } else if !hasManuallyEditedName && newCategory == .custom {
                    name = ""
                }
            }
            .alert(
                L10n.string("vehicle.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
    }

    private func defaultUsageInterval(for unit: UsageUnit) -> Double {
        switch unit {
        case .kilometers: 10_000
        case .miles: 6_000
        case .hours: 20
        case .cycles: 50
        }
    }

    private func sanitizedOptional(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func makeComponent(attachedTo owner: Vehicle?) -> MaintenanceComponent {
        let resolvedName = trimmedName.isEmpty
            ? L10n.string(category.localizationKey, language: activeLanguage)
            : trimmedName

        let resolvedMultiplier: Double = vehicle.trackUsageMode != .roadOnly
            ? min(8.0, max(1.0, trackWearMultiplier))
            : 1.0
        let resolvedMaxHeatCycles: Int? = (vehicle.trackUsageMode != .roadOnly && trackHeatCyclesEnabled)
            ? max(1, maxHeatCycles)
            : nil
        let resolvedTireWarmers: Bool = vehicle.trackUsageMode != .roadOnly
            && TrackEngine.isTireComponentCategory(category)
            && usesTireWarmers

        let wearState = previewState

        return MaintenanceComponent(
            vehicle: owner,
            name: resolvedName,
            category: category,
            triggerMode: triggerMode,
            usageInterval: resolvedUsageInterval,
            timeIntervalMonths: resolvedTimeMonths,
            lastResetCounter: wearState.lastResetCounter,
            lastResetDate: wearState.lastResetDate,
            accumulatedUsageBeforePause: wearState.accumulatedUsageBeforePause,
            trackWearMultiplier: resolvedMultiplier,
            maxHeatCycles: resolvedMaxHeatCycles,
            currentHeatCycles: resolvedMaxHeatCycles == nil ? 0 : max(0, currentHeatCycles),
            usesTireWarmers: resolvedTireWarmers,
            warningThresholdPct: warningThresholdPct,
            partNumber: sanitizedOptional(partNumber),
            technicalSpec: sanitizedOptional(technicalSpec),
            purchaseURL: sanitizedOptional(purchaseURL)
        )
    }

    private func saveComponent() {
        if let onCreateDraft {
            onCreateDraft(makeComponent(attachedTo: nil))
            dismiss()
            return
        }

        let component = makeComponent(attachedTo: vehicle)
        vehicle.components.append(component)
        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            dismiss()
        } catch {
            vehicle.components.removeAll { $0.id == component.id }
            modelContext.delete(component)
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }
}

// MARK: - Add Deadline Sheet

/// Modal form creating a new `DocumentDeadline` (inspection, insurance, road tax, warranty, or custom) on a `Vehicle`.
struct AddDeadlineSheet: View {
    let vehicle: Vehicle
    var editingDeadline: DocumentDeadline? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?
    @Environment(\.calendar) private var calendar

    @State private var kind: DeadlineKind = .assicurazione
    @State private var title: String = ""
    @State private var hasManuallyEditedTitle: Bool = false
    @State private var expiryDate: Date = .now
    @State private var estimatedCost: Double? = nil
    @State private var counterLimit: Double? = nil
    @State private var hasRecurrence: Bool = false
    @State private var recurrenceMonths: Int = 12
    @State private var providerName: String = ""
    @State private var policyOrContractNumber: String = ""
    @State private var notes: String = ""
    @State private var documentAttachmentPath: String? = nil
    @State private var isParsingDocument: Bool = false
    /// Add mode only: the vehicle's existing single-entry deadline the form is now editing.
    @State private var adoptedDeadline: DocumentDeadline? = nil
    /// Fields the user typed in this sheet: a document read later never overwrites them.
    @State private var editedFields: Set<DeadlineDocumentField> = []
    /// Fields filled by the last document read (highlighted until edited).
    @State private var filledFields: Set<DeadlineDocumentField> = []
    @State private var readFeedback: DocumentReadFeedback? = nil
    /// Older-document question: the read result and picked file waiting for the user's answer.
    /// The picked file is not attached until the user chooses, so Save can never store it unasked.
    @State private var pendingOlderFill: DeadlineDocumentFill? = nil
    @State private var pendingDocumentPath: String? = nil
    @State private var isShowingOlderDocumentQuestion: Bool = false
    /// "Only archive": these documents go to the history on Save; saved values stay.
    @State private var archiveOnlyDocuments: [ArchivedDeadlineDocument] = []
    /// Files saved by this sheet. On Cancel or after Save, those no deadline references are deleted.
    @State private var sessionDocumentPaths: Set<String> = []

    @State private var hasInitialized: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isWarrantyKind: Bool {
        kind == .warrantyManufacturer || kind == .warrantyExtended
    }

    /// The deadline Save writes into: the one being edited, or the existing entry adopted in add mode.
    private var targetDeadline: DocumentDeadline? {
        editingDeadline ?? adoptedDeadline
    }

    /// Kinds offered by the picker. While editing, a single-entry kind already used by another
    /// deadline of the vehicle is hidden (inspection, insurance and road tax are one per vehicle).
    private var selectableKinds: [DeadlineKind] {
        guard let editingDeadline else { return DeadlineKind.allCases }
        return DeadlineKind.allCases.filter { option in
            option == editingDeadline.kind
                || DeadlineUniqueness.existingEntry(
                    of: option,
                    in: vehicle.deadlines,
                    excludingID: editingDeadline.id
                ) == nil
        }
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { title },
            set: { newValue in
                hasManuallyEditedTitle = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                title = newValue
            }
        )
    }

    private func markEdited(_ field: DeadlineDocumentField) {
        editedFields.insert(field)
        filledFields.remove(field)
    }

    /// Writes of the unchanged value (a field gaining or losing focus) are not edits.
    private var expiryDateBinding: Binding<Date> {
        Binding(get: { expiryDate }, set: { newValue in
            guard newValue != expiryDate else { return }
            expiryDate = newValue
            markEdited(.expiryDate)
        })
    }

    private var costBinding: Binding<Double?> {
        Binding(get: { estimatedCost }, set: { newValue in
            guard newValue != estimatedCost else { return }
            estimatedCost = newValue
            markEdited(.cost)
        })
    }

    private var providerBinding: Binding<String> {
        Binding(get: { providerName }, set: { newValue in
            guard newValue != providerName else { return }
            providerName = newValue
            markEdited(.provider)
        })
    }

    private var policyBinding: Binding<String> {
        Binding(get: { policyOrContractNumber }, set: { newValue in
            guard newValue != policyOrContractNumber else { return }
            policyOrContractNumber = newValue
            markEdited(.policyNumber)
        })
    }

    private var notesBinding: Binding<String> {
        Binding(get: { notes }, set: { newValue in
            guard newValue != notes else { return }
            notes = newValue
            markEdited(.notes)
        })
    }

    /// Applies kind defaults only when the USER changes the kind; programmatic changes
    /// (initializeIfNeeded loading an existing deadline) never overwrite date or recurrence.
    /// In add mode, choosing a single-entry kind the vehicle already has opens that entry instead.
    private var kindBinding: Binding<DeadlineKind> {
        Binding(
            get: { kind },
            set: { newKind in
                guard newKind != kind else { return }
                kind = newKind
                filledFields = []
                readFeedback = nil
                archiveOnlyDocuments = []
                guard editingDeadline == nil else {
                    applyDefaults(for: newKind, forceDateUpdate: false)
                    return
                }
                if let existing = DeadlineUniqueness.existingEntry(of: newKind, in: vehicle.deadlines) {
                    adopt(existing)
                } else {
                    if adoptedDeadline != nil {
                        clearAdoptedFields()
                    }
                    applyDefaults(for: newKind, forceDateUpdate: true)
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.string("vehicle.deadline_add.details_section", language: activeLanguage)) {
                    Picker(
                        L10n.string("vehicle.deadline_add.kind", language: activeLanguage),
                        selection: kindBinding
                    ) {
                        ForEach(selectableKinds, id: \.self) { option in
                            Text(L10n.string(option.localizationKey, language: activeLanguage))
                                .tag(option)
                        }
                    }
                    // The older-document check is made against the entry of the kind being read.
                    .disabled(isParsingDocument)

                    if adoptedDeadline != nil {
                        Text(L10n.string("vehicle.deadline_add.existing_hint", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if selectableKinds.count < DeadlineKind.allCases.count {
                        Text(L10n.string("vehicle.deadline_add.single_kind_hint", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent(L10n.string("vehicle.deadline_add.title", language: activeLanguage)) {
                        TextField(
                            L10n.string("vehicle.deadline_add.title_placeholder", language: activeLanguage),
                            text: titleBinding
                        )
                        .multilineTextAlignment(.trailing)
                    }

                    DatePicker(
                        L10n.string("vehicle.deadline_add.expiry_date", language: activeLanguage),
                        selection: expiryDateBinding,
                        displayedComponents: .date
                    )
                    .documentReadHighlight(filledFields.contains(.expiryDate), language: activeLanguage)

                    if kind == .bollo {
                        Text(RoadTaxDueText.payableUntil(
                            BureaucracyEngine.roadTaxPaymentDeadline(dueDate: expiryDate, calendar: calendar),
                            locale: locale,
                            language: activeLanguage
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    if hasRecurrence, !isWarrantyKind,
                       BureaucracyEngine.scheduleForDueDate(kind: kind, dueDate: expiryDate, calendar: calendar).isPastDue {
                        Text(L10n.string("vehicle.deadline_add.past_due_hint", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    HStack(spacing: OverstintSpacing.sm) {
                        Text(L10n.string("vehicle.deadline_add.cost", language: activeLanguage))
                        Spacer()
                        TextField(
                            "0",
                            value: costBinding,
                            format: .number.precision(.fractionLength(0...2))
                        )
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                    }
                    .documentReadHighlight(filledFields.contains(.cost), language: activeLanguage)

                    if kind == .revisione, let registrationDate = vehicle.registrationDate {
                        Button {
                            expiryDate = BureaucracyEngine.inspectionSchedule(
                                registrationDate: registrationDate,
                                calendar: calendar
                            ).date
                        } label: {
                            Label(
                                L10n.string("vehicle.deadline_add.suggest_inspection_rule", language: activeLanguage),
                                systemImage: "wand.and.stars"
                            )
                            .font(.subheadline)
                        }
                    }

                    if isWarrantyKind {
                        HStack(spacing: OverstintSpacing.sm) {
                            Text(L10n.string("vehicle.deadline_add.counter_limit", language: activeLanguage))
                            Spacer()
                            TextField(
                                L10n.string("vehicle.deadline_add.counter_limit_placeholder", language: activeLanguage),
                                value: $counterLimit,
                                format: .number.precision(.fractionLength(0...1))
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()

                            Text(L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(
                        L10n.string("vehicle.deadline_add.recurrence_toggle", language: activeLanguage),
                        isOn: $hasRecurrence
                    )

                    if hasRecurrence {
                        Stepper(value: $recurrenceMonths, in: 1...120) {
                            HStack {
                                Text(L10n.string("vehicle.deadline_add.recurrence_months", language: activeLanguage))
                                Spacer()
                                Text(
                                    L10n.format(
                                        "component.config.months_format",
                                        language: activeLanguage,
                                        Int64(recurrenceMonths)
                                    )
                                )
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }
                        }
                    }
                }

                Section(L10n.string("vehicle.deadline_add.provider_section", language: activeLanguage)) {
                    LabeledContent(L10n.string("vehicle.deadline_add.provider", language: activeLanguage)) {
                        TextField(
                            L10n.string("common.optional", language: activeLanguage),
                            text: providerBinding
                        )
                        .multilineTextAlignment(.trailing)
                        .documentReadHighlight(filledFields.contains(.provider), language: activeLanguage)
                    }

                    LabeledContent(L10n.string("vehicle.deadline_add.policy_number", language: activeLanguage)) {
                        TextField(
                            L10n.string("common.optional", language: activeLanguage),
                            text: policyBinding
                        )
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .documentReadHighlight(filledFields.contains(.policyNumber), language: activeLanguage)
                    }

                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        Text(L10n.string("vehicle.deadline_add.notes", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField(
                            L10n.string("common.optional", language: activeLanguage),
                            text: notesBinding,
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .documentReadHighlight(filledFields.contains(.notes), language: activeLanguage)
                        .accessibilityLabel(L10n.string("vehicle.deadline_add.notes", language: activeLanguage))
                    }
                }

                Section(L10n.string("documents.deadline.section_title", language: activeLanguage)) {
                    DocumentUploadMenu(
                        labelKey: documentAttachmentPath == nil
                            ? "documents.upload.add_certificate"
                            : "documents.upload.replace",
                        isProcessing: isParsingDocument
                    ) { data, isPDF, ext in
                        handleDeadlineDocumentPicked(data: data, isPDF: isPDF, fileExtension: ext)
                    }

                    if let readFeedback {
                        DocumentReadFeedbackView(feedback: readFeedback, locale: locale, language: activeLanguage)
                    }

                    if documentAttachmentPath != nil {
                        HStack {
                            Label(
                                L10n.string("documents.status.attached", language: activeLanguage),
                                systemImage: "checkmark.circle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(.green)

                            Spacer()

                            Button(role: .destructive) {
                                documentAttachmentPath = nil
                            } label: {
                                Text(L10n.string("common.remove", language: activeLanguage))
                                    .font(.caption)
                            }
                        }
                    }
                }
            }
            .navigationTitle(
                L10n.string(
                    targetDeadline == nil ? "vehicle.deadline_add.nav_title" : "vehicle.deadline_edit.nav_title",
                    language: activeLanguage
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        deleteUnreferencedSessionDocuments()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        saveDeadline()
                    }
                    .fontWeight(.semibold)
                    .disabled(isParsingDocument)
                }
            }
            .onAppear(perform: initializeIfNeeded)
            .interactiveDismissDisabled(!sessionDocumentPaths.isEmpty)
            .alert(
                L10n.string("vehicle.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
            .confirmationDialog(
                L10n.string("documents.read.older.title", language: activeLanguage),
                isPresented: $isShowingOlderDocumentQuestion,
                titleVisibility: .visible,
                presenting: pendingOlderFill
            ) { fill in
                Button(L10n.string("documents.read.older.overwrite", language: activeLanguage)) {
                    if let pendingDocumentPath { documentAttachmentPath = pendingDocumentPath }
                    applyDocumentFill(fill)
                    discardPickedDocument()
                }
                Button(L10n.string("documents.read.older.archive_only", language: activeLanguage)) {
                    archiveOnlyPickedDocument(fill)
                }
                Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {
                    discardPickedDocument()
                }
            } message: { fill in
                Text(
                    DocumentReadText.olderMessage(
                        documentDate: fill.documentDate ?? expiryDate,
                        recordedDate: targetDeadline?.expiryDate ?? expiryDate,
                        locale: locale,
                        language: activeLanguage
                    )
                )
            }
        }
    }

    private func initializeIfNeeded() {
        guard !hasInitialized else { return }
        hasInitialized = true

        if let existing = editingDeadline {
            loadFields(from: existing)
            return
        }

        let roadKinds: [DeadlineKind] = [.assicurazione, .revisione, .bollo]
        let initialKind: DeadlineKind = BureaucracyEngine.shouldGenerateRoadDeadlines(for: vehicle.trackUsageMode)
            ? (roadKinds.first { DeadlineUniqueness.existingEntry(of: $0, in: vehicle.deadlines) == nil } ?? .custom)
            : .warrantyManufacturer
        kind = initialKind
        applyDefaults(for: initialKind, forceDateUpdate: true)
    }

    /// Copies a stored deadline into the form.
    private func loadFields(from existing: DocumentDeadline) {
        kind = existing.kind
        title = existing.title
        hasManuallyEditedTitle = true
        expiryDate = existing.expiryDate
        estimatedCost = existing.estimatedCost
        counterLimit = existing.counterLimit
        if let months = existing.recurrenceMonths, months > 0 {
            hasRecurrence = true
            recurrenceMonths = months
        } else {
            hasRecurrence = false
        }
        providerName = existing.providerName ?? ""
        policyOrContractNumber = existing.policyOrContractNumber ?? ""
        notes = existing.notes ?? ""
        documentAttachmentPath = existing.documentAttachmentPath
    }

    /// Add mode: the chosen single-entry kind already exists, so the form switches to that entry.
    /// A document picked in this sheet before switching is kept (Save archives the old one).
    private func adopt(_ existing: DocumentDeadline) {
        editedFields = []
        let newlyPickedDocument = adoptedDeadline == nil ? documentAttachmentPath : nil
        loadFields(from: existing)
        adoptedDeadline = existing
        if let newlyPickedDocument {
            documentAttachmentPath = newlyPickedDocument
        }
        archiveOnlyDocuments = []
    }

    /// Add mode: leaving an adopted entry for a kind that does not exist yet starts a blank form.
    private func clearAdoptedFields() {
        adoptedDeadline = nil
        editedFields = []
        archiveOnlyDocuments = []
        title = ""
        hasManuallyEditedTitle = false
        estimatedCost = nil
        counterLimit = nil
        providerName = ""
        policyOrContractNumber = ""
        notes = ""
        documentAttachmentPath = nil
    }

    private func applyDefaults(for newKind: DeadlineKind, forceDateUpdate: Bool) {
        if !hasManuallyEditedTitle {
            title = L10n.string(newKind.localizationKey, language: activeLanguage)
        }

        switch newKind {
        case .revisione:
            hasRecurrence = true
            recurrenceMonths = 24
            if forceDateUpdate {
                if let registrationDate = vehicle.registrationDate {
                    expiryDate = BureaucracyEngine.inspectionSchedule(
                        registrationDate: registrationDate,
                        calendar: calendar
                    ).date
                } else {
                    expiryDate = calendar.date(byAdding: .year, value: 1, to: .now) ?? .now
                }
            }
        case .assicurazione:
            hasRecurrence = true
            recurrenceMonths = 12
            if forceDateUpdate {
                expiryDate = calendar.date(byAdding: .year, value: 1, to: .now) ?? .now
            }
        case .bollo:
            hasRecurrence = true
            recurrenceMonths = 12
            if forceDateUpdate {
                if let registrationDate = vehicle.registrationDate {
                    expiryDate = BureaucracyEngine.roadTaxSchedule(
                        registrationDate: registrationDate,
                        calendar: calendar
                    ).date
                } else {
                    expiryDate = calendar.date(byAdding: .year, value: 1, to: .now) ?? .now
                }
            }
        case .warrantyManufacturer, .warrantyExtended:
            hasRecurrence = false
            if forceDateUpdate {
                expiryDate = calendar.date(byAdding: .year, value: 2, to: .now) ?? .now
            }
        case .custom:
            hasRecurrence = false
            if forceDateUpdate {
                expiryDate = calendar.date(byAdding: .month, value: 6, to: .now) ?? .now
            }
        }
    }

    private func sanitizedOptional(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func handleDeadlineDocumentPicked(data: Data, isPDF: Bool, fileExtension: String) {
        isParsingDocument = true
        readFeedback = nil
        let pickedKind = kind
        Task { @MainActor in
            defer { isParsingDocument = false }
            guard let savedPath = try? await LocalMediaStore.shared.saveDocumentData(
                data,
                fileExtension: fileExtension
            ) else {
                // Nothing is read when the file cannot be stored: there would be nothing to attach or archive.
                saveErrorMessage = L10n.string("documents.upload.save_failed", language: activeLanguage)
                isShowingSaveError = true
                return
            }
            sessionDocumentPaths.insert(savedPath)

            guard pickedKind == .assicurazione || pickedKind == .bollo else {
                documentAttachmentPath = savedPath
                return
            }
            let parsed = await DocumentParserAI.parseDeadline(
                data: data,
                isPDF: isPDF,
                kind: pickedKind,
                aiService: LocalAIService.shared,
                language: activeLanguage
            )
            // The kind picker is disabled while reading; if the kind changed anyway, apply nothing
            // (the unused file is deleted when the sheet closes).
            guard pickedKind == kind else { return }
            // Form values and edits are read AFTER parsing, so typing during parsing is never overwritten.
            let fill = DeadlineDocumentApplier.fill(
                parsed: parsed,
                kind: pickedKind,
                form: DeadlineFormValues(
                    expiryDate: expiryDate,
                    cost: estimatedCost,
                    providerName: providerName,
                    policyNumber: policyOrContractNumber,
                    notes: notes
                ),
                userEdited: editedFields,
                recordedExpiryDate: targetDeadline?.expiryDate,
                registrationDate: vehicle.registrationDate,
                language: activeLanguage,
                calendar: calendar
            )
            if fill.isOlderThanRecorded {
                pendingOlderFill = fill
                pendingDocumentPath = savedPath
                isShowingOlderDocumentQuestion = true
            } else {
                documentAttachmentPath = savedPath
                applyDocumentFill(fill)
            }
        }
    }

    /// Writes the values read from a document into the form (state only; Save persists them).
    private func applyDocumentFill(_ fill: DeadlineDocumentFill) {
        expiryDate = fill.values.expiryDate
        estimatedCost = fill.values.cost
        providerName = fill.values.providerName
        policyOrContractNumber = fill.values.policyNumber
        notes = fill.values.notes
        filledFields = fill.filledFields
        readFeedback = DocumentReadFeedback(fill: fill)
    }

    /// Older document, "Only archive": saved values and current attachment stay; Save adds it to the history.
    private func archiveOnlyPickedDocument(_ fill: DeadlineDocumentFill) {
        if let pickedPath = pendingDocumentPath, let documentDate = fill.documentDate {
            archiveOnlyDocuments.append(
                ArchivedDeadlineDocument(
                    documentPath: pickedPath,
                    expiryDate: documentDate,
                    cost: fill.documentCost
                )
            )
        }
        filledFields = []
        discardPickedDocument()
    }

    /// Older document, "Cancel": drop the picked document, change nothing else.
    private func discardPickedDocument() {
        pendingDocumentPath = nil
        pendingOlderFill = nil
    }

    /// Deletes the files saved by this sheet that no deadline of the vehicle references (current attachment
    /// or history). Call on Cancel (nothing was saved) and after a successful save. Files are new and unique
    /// to this sheet, so only this vehicle's deadlines can reference them.
    private func deleteUnreferencedSessionDocuments() {
        let referenced = Set(vehicle.deadlines.flatMap { deadline in
            [deadline.documentAttachmentPath].compactMap { $0 } + deadline.archivedDocuments.map(\.documentPath)
        })
        let unreferenced = sessionDocumentPaths.subtracting(referenced)
        sessionDocumentPaths = []
        guard !unreferenced.isEmpty else { return }
        Task {
            for path in unreferenced {
                try? await LocalMediaStore.shared.delete(relativePath: path)
            }
        }
    }

    private func saveDeadline() {
        let resolvedTitle = trimmedTitle.isEmpty
            ? L10n.string(kind.localizationKey, language: activeLanguage)
            : trimmedTitle
        let resolvedCost = estimatedCost.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let resolvedCounterLimit = isWarrantyKind ? counterLimit.flatMap { $0 > 0 ? $0 : nil } : nil
        let resolvedRecurrence = hasRecurrence ? max(1, recurrenceMonths) : nil

        // Never a second inspection, road tax or insurance: save into the existing entry.
        let saveTarget = editingDeadline
            ?? adoptedDeadline
            ?? DeadlineUniqueness.existingEntry(of: kind, in: vehicle.deadlines)
        if let existing = saveTarget {
            if let newPath = documentAttachmentPath,
               let oldPath = existing.documentAttachmentPath,
               newPath != oldPath {
                existing.archiveCurrentDocumentIfPresent()
            }
            for archiveOnlyDocument in archiveOnlyDocuments {
                existing.archiveOnly(archiveOnlyDocument)
            }
            existing.kind = kind
            existing.title = resolvedTitle
            existing.expiryDate = expiryDate
            existing.estimatedCost = resolvedCost
            existing.counterLimit = resolvedCounterLimit
            existing.recurrenceMonths = resolvedRecurrence
            existing.policyOrContractNumber = sanitizedOptional(policyOrContractNumber)
            existing.providerName = sanitizedOptional(providerName)
            existing.documentAttachmentPath = documentAttachmentPath
            existing.notes = sanitizedOptional(notes)

            do {
                try modelContext.save()
                NotificationScheduler.triggerReschedule(
                    in: modelContext,
                    preferences: preferences,
                    language: activeLanguage
                )
                deleteUnreferencedSessionDocuments()
                dismiss()
            } catch {
                saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
                isShowingSaveError = true
            }
            return
        }

        let deadline = DocumentDeadline(
            vehicle: vehicle,
            kind: kind,
            title: resolvedTitle,
            expiryDate: expiryDate,
            counterLimit: resolvedCounterLimit,
            recurrenceMonths: resolvedRecurrence,
            estimatedCost: resolvedCost,
            policyOrContractNumber: sanitizedOptional(policyOrContractNumber),
            providerName: sanitizedOptional(providerName),
            documentAttachmentPath: documentAttachmentPath,
            notes: sanitizedOptional(notes)
        )

        vehicle.deadlines.append(deadline)
        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            deleteUnreferencedSessionDocuments()
            dismiss()
        } catch {
            vehicle.deadlines.removeAll { $0.id == deadline.id }
            modelContext.delete(deadline)
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }
}

// MARK: - Edit Vehicle Visual Sheet

/// Modal studio visual editor allowing cutout photo, Image Playground artwork, silhouette,
/// and accent color updates on an existing `Vehicle` with orphan-safe media cleanup.
struct VehicleVisualSheet: View {
    let vehicle: Vehicle
    let worstStatus: WearStatus

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    @State private var visualStyle: VehicleVisualStyle
    @State private var silhouetteCategory: SilhouetteCategory
    @State private var accentHexColor: String
    @State private var heroImagePath: String?
    @State private var createdTempMediaPaths: [String] = []
    @State private var isSaving: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    private let originalVisualStyle: VehicleVisualStyle
    private let originalSilhouetteCategory: SilhouetteCategory
    private let originalAccentHexColor: String
    private let originalHeroImagePath: String?

    init(vehicle: Vehicle, worstStatus: WearStatus = .ok) {
        self.vehicle = vehicle
        self.worstStatus = worstStatus
        self.originalVisualStyle = vehicle.visualStyle
        self.originalSilhouetteCategory = vehicle.silhouetteCategory
        self.originalAccentHexColor = vehicle.accentHexColor
        self.originalHeroImagePath = vehicle.heroImagePath
        self._visualStyle = State(initialValue: vehicle.visualStyle)
        self._silhouetteCategory = State(initialValue: vehicle.silhouetteCategory)
        self._accentHexColor = State(initialValue: vehicle.accentHexColor)
        self._heroImagePath = State(initialValue: vehicle.heroImagePath)
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OverstintSpacing.lg) {
                    VehicleHeroCard(
                        name: vehicle.name,
                        brand: vehicle.brand,
                        model: vehicle.model,
                        year: vehicle.year,
                        licensePlate: vehicle.licensePlate,
                        usageUnit: vehicle.usageUnit,
                        currentCounter: vehicle.currentCounter,
                        accentHexColor: accentHexColor,
                        visualStyle: visualStyle,
                        silhouetteCategory: silhouetteCategory,
                        heroImagePath: heroImagePath,
                        trackUsageMode: vehicle.trackUsageMode,
                        isInSeasonalStorage: vehicle.isInSeasonalStorage,
                        worstStatus: worstStatus
                    )

                    VehicleVisualEditorSection(
                        visualStyle: $visualStyle,
                        silhouetteCategory: $silhouetteCategory,
                        accentHexColor: $accentHexColor,
                        heroImagePath: $heroImagePath,
                        vehicleType: vehicle.type,
                        brand: vehicle.brand,
                        model: vehicle.model,
                        onCreatedTempImagePath: { newPath in
                            if !createdTempMediaPaths.contains(newPath) {
                                createdTempMediaPaths.append(newPath)
                            }
                        }
                    )
                }
                .padding(.horizontal, OverstintSpacing.lg)
                .padding(.vertical, OverstintSpacing.md)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(L10n.string("vehicle.visual_sheet.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        Task {
                            await cancelEditing()
                        }
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        Task {
                            await saveChanges()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
            .interactiveDismissDisabled(!createdTempMediaPaths.isEmpty)
            .alert(
                L10n.string("vehicle.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
    }

    private func cancelEditing() async {
        await VehicleMediaCleanup.deleteFiles(at: createdTempMediaPaths)
        createdTempMediaPaths.removeAll()
        dismiss()
    }

    private func saveChanges() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        vehicle.visualStyle = visualStyle
        vehicle.silhouetteCategory = silhouetteCategory
        vehicle.accentHexColor = accentHexColor
        vehicle.heroImagePath = heroImagePath

        do {
            try modelContext.save()
        } catch {
            vehicle.visualStyle = originalVisualStyle
            vehicle.silhouetteCategory = originalSilhouetteCategory
            vehicle.accentHexColor = originalAccentHexColor
            vehicle.heroImagePath = originalHeroImagePath
            saveErrorMessage = L10n.string("vehicle.save_error.message", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        var supersededPaths = createdTempMediaPaths.filter { $0 != heroImagePath }
        if let originalHeroImagePath, originalHeroImagePath != heroImagePath {
            supersededPaths.append(originalHeroImagePath)
        }
        if !supersededPaths.isEmpty {
            await VehicleMediaCleanup.deleteFiles(at: supersededPaths)
        }

        dismiss()
    }
}
