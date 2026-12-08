import SwiftData
import SwiftUI
import UIKit

/// Modal sheet for creating or editing a `TrackDay` record with circuit quick-picks,
/// weather & unit-aware temperature conversion (`°C`/`°F`), usage logging with post-apply
/// locking, setup selection, currency-aware costs, and optional immediate wear application.
struct TrackDayFormSheet: View {
    let vehicle: Vehicle
    let trackDayToEdit: TrackDay?
    let onSaved: (@MainActor (TrackDay) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()

    @Query(sort: \UserCircuit.createdAt) private var userCircuitRecords: [UserCircuit]

    @State private var circuitName: String = ""
    @State private var circuitID: String?
    @State private var circuitLayoutID: String?
    /// Last name set programmatically (stored day, picker, recent). Only a different typed name clears the circuit identity.
    @State private var lastAppliedCircuitName: String?
    @State private var lengthText: String = ""
    @State private var addTypedCircuitToDatabase: Bool = true
    @State private var isShowingCircuitPicker: Bool = false
    @State private var date: Date = .now
    @State private var weatherCondition: TrackWeather = .sunny
    @State private var ambientTempText: String = ""
    @State private var trackTempText: String = ""
    @State private var trackUsageText: String = ""
    @State private var isManualUsage: Bool = false
    @State private var appliedSetupID: UUID?
    @State private var applyWearOnSave: Bool = false
    @State private var registrationCostText: String = ""
    @State private var logisticsCostText: String = ""
    @State private var notes: String = ""

    @State private var didInitialize: Bool = false
    @State private var isSaving: Bool = false
    @State private var didSaveTrigger: Int = 0
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    /// Creates a track day form sheet for adding a new `TrackDay` or editing an existing one.
    init(
        vehicle: Vehicle,
        trackDayToEdit: TrackDay? = nil,
        onSaved: (@MainActor (TrackDay) -> Void)? = nil
    ) {
        self.vehicle = vehicle
        self.trackDayToEdit = trackDayToEdit
        self.onSaved = onSaved
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var resolvedPreferences: AppPreferences {
        environmentPreferences ?? fallbackPreferences
    }

    private var activeTemperatureUnit: TemperatureUnitPreference {
        resolvedPreferences.effectiveTemperatureUnit(locale: locale)
    }

    private var activeCurrencyCode: String {
        resolvedPreferences.effectiveCurrencyCode(locale: locale)
    }

    private var temperatureUnitSymbol: String {
        L10n.string(activeTemperatureUnit.localizationKey, language: activeLanguage)
    }

    private var usageUnitSymbol: String {
        L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage)
    }

    private var isCreating: Bool {
        trackDayToEdit == nil
    }

    private var isUsageLockedAfterApply: Bool {
        trackDayToEdit?.multiplierApplied == true
    }

    private var trimmedCircuitName: String {
        circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedCircuit: ResolvedCircuit? {
        guard let circuitID else { return nil }
        return CircuitDirectory.circuit(
            id: circuitID,
            in: CircuitStore.resolvedCircuits(records: userCircuitRecords)
        )
    }

    private var parsedLength: (value: Double?, isValid: Bool) {
        let trimmed = lengthText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, true) }
        guard let meters = CircuitDirectory.lengthMeters(fromInput: trimmed, language: activeLanguage) else {
            return (nil, false)
        }
        return (meters, true)
    }

    /// Typed circuit (not from the list) with a valid length and no circuit of that name: it can be added to Circuits (G2).
    private var canAddTypedCircuit: Bool {
        guard !isUsageLockedAfterApply,
              circuitID == nil,
              !trimmedCircuitName.isEmpty,
              parsedLength.value != nil else {
            return false
        }
        return !CircuitDirectory.containsCircuit(
            named: trimmedCircuitName,
            in: CircuitStore.resolvedCircuits(records: userCircuitRecords)
        )
    }

    private var orderedTrackDays: [TrackDay] {
        vehicle.trackDays.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var suggestedCircuits: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        let orderedDays = orderedTrackDays
        for day in orderedDays {
            let trimmed = day.circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    private var sortedSetups: [VehicleSetup] {
        vehicle.setups.sorted { lhs, rhs in
            if lhs.isRoadBaseline != rhs.isRoadBaseline {
                return lhs.isRoadBaseline && !rhs.isRoadBaseline
            }
            let lhsIsActive = lhs.id == vehicle.activeSetupID
            let rhsIsActive = rhs.id == vehicle.activeSetupID
            if lhsIsActive != rhsIsActive {
                return lhsIsActive && !rhsIsActive
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var parsedAmbientTempC: (value: Double?, isValid: Bool) {
        let result = parseOptionalNonNegativeDecimal(ambientTempText)
        guard result.isValid, let displayValue = result.value else {
            return (nil, result.isValid)
        }
        let celsius = resolvedPreferences.convertTemperatureToCelsius(displayValue, locale: locale)
        guard celsius.isFinite else {
            return (nil, false)
        }
        return (celsius, true)
    }

    private var parsedTrackTempC: (value: Double?, isValid: Bool) {
        let result = parseOptionalNonNegativeDecimal(trackTempText)
        guard result.isValid, let displayValue = result.value else {
            return (nil, result.isValid)
        }
        let celsius = resolvedPreferences.convertTemperatureToCelsius(displayValue, locale: locale)
        guard celsius.isFinite else {
            return (nil, false)
        }
        return (celsius, true)
    }

    private var canCompute: Bool {
        switch vehicle.usageUnit {
        case .kilometers, .miles:
            return parsedLength.value != nil
        case .hours:
            return true
        case .cycles:
            return false
        }
    }

    private var isManualUsageEffective: Bool {
        !canCompute || isManualUsage
    }

    private func computedUsage(lengthMeters: Double?) -> Double? {
        guard let existing = trackDayToEdit else { return nil }
        return TrackEngine.computedTrackUsage(
            unit: vehicle.usageUnit,
            lengthMeters: lengthMeters,
            lapCounts: existing.sessions.map(\.lapCount),
            durationMinutes: existing.sessions.map(\.durationMinutes)
        )
    }

    private var displayedComputedUsage: Double {
        computedUsage(lengthMeters: parsedLength.value)
            ?? max(0, trackDayToEdit?.trackUsageAmount ?? 0)
    }

    private var computedUsageHintKey: String {
        vehicle.usageUnit == .hours
            ? "track.day.form.usage_from_minutes_hint"
            : "track.day.form.usage_from_laps_hint"
    }

    private var forcedManualHintKey: String {
        vehicle.usageUnit == .cycles
            ? "track.day.form.usage_manual_only_hint"
            : "track.day.form.usage_needs_length_hint"
    }

    private var parsedTrackUsage: (value: Double, isValid: Bool) {
        if let existing = trackDayToEdit, existing.multiplierApplied {
            return (max(0, existing.trackUsageAmount), true)
        }
        if !isManualUsageEffective {
            return (displayedComputedUsage, true)
        }
        let result = parseOptionalNonNegativeDecimal(trackUsageText)
        return (result.value ?? 0.0, result.isValid)
    }

    private var parsedRegistrationCost: (value: Double, isValid: Bool) {
        let result = parseOptionalNonNegativeDecimal(registrationCostText)
        return (result.value ?? 0.0, result.isValid)
    }

    private var parsedLogisticsCost: (value: Double, isValid: Bool) {
        let result = parseOptionalNonNegativeDecimal(logisticsCostText)
        return (result.value ?? 0.0, result.isValid)
    }

    private var canSave: Bool {
        !trimmedCircuitName.isEmpty
            && parsedAmbientTempC.isValid
            && parsedTrackTempC.isValid
            && parsedLength.isValid
            && parsedTrackUsage.isValid
            && parsedRegistrationCost.isValid
            && parsedLogisticsCost.isValid
            && !isSaving
    }

    private var navigationTitleKey: String {
        isCreating ? "track.day.form.nav_title_new" : "track.day.form.nav_title_edit"
    }

    var body: some View {
        NavigationStack {
            Form {
                circuitAndDateSection
                conditionsSection
                usageAndSetupSection
                costsAndNotesSection
            }
            .navigationTitle(L10n.string(navigationTitleKey, language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save", language: activeLanguage)) {
                        saveTrackDay()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(L10n.string("common.done", language: activeLanguage)) {
                        dismissKeyboard()
                    }
                }
            }
            .sensoryFeedback(.success, trigger: didSaveTrigger)
            .onAppear(perform: initializeIfNeeded)
            .onChange(of: circuitName) { _, newName in
                clearCircuitIdentityIfRenamed(newName)
            }
            .sheet(isPresented: $isShowingCircuitPicker) {
                CircuitPickerSheet(mode: .circuitAndLayout) { selection in
                    applyCircuitSelection(selection)
                }
            }
            .onChange(of: activeTemperatureUnit) { oldUnit, newUnit in
                convertVisibleTemperatures(from: oldUnit, to: newUnit)
            }
            .onChange(of: parsedTrackUsage.value) { _, newValue in
                if newValue <= 0 && applyWearOnSave {
                    applyWearOnSave = false
                }
            }
            .alert(
                L10n.string("track.day.form.error_title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
    }

    // MARK: - Form Sections

    private var circuitAndDateSection: some View {
        Section {
            Button {
                isShowingCircuitPicker = true
            } label: {
                Label(
                    L10n.string("circuit.picker.choose_button", language: activeLanguage),
                    systemImage: "list.bullet"
                )
            }
            .disabled(isUsageLockedAfterApply)

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("track.day.form.circuit_label", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField(
                    L10n.string("track.day.form.circuit_placeholder", language: activeLanguage),
                    text: $circuitName
                )
                .textInputAutocapitalization(.words)
                .disabled(isUsageLockedAfterApply)
            }

            if let circuit = selectedCircuit, circuit.layouts.count > 1 {
                Picker(
                    L10n.string("track.day.form.circuit_layout_label", language: activeLanguage),
                    selection: layoutSelection
                ) {
                    Text(L10n.string("common.none", language: activeLanguage)).tag(String?.none)
                    ForEach(circuit.layouts) { layout in
                        Text(circuitLayoutLabel(layout, language: activeLanguage))
                            .tag(Optional<String>.some(layout.id))
                    }
                }
                .disabled(isUsageLockedAfterApply)
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                LabeledContent(L10n.string("track.day.form.circuit_length_label", language: activeLanguage)) {
                    HStack(spacing: OverstintSpacing.sm) {
                        TextField(
                            L10n.string("circuit.editor.length_hint", language: activeLanguage),
                            text: $lengthText
                        )
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(minWidth: 84)
                        .disabled(isUsageLockedAfterApply)

                        Text(L10n.string("unit.km", language: activeLanguage))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if !parsedLength.isValid {
                    Text(L10n.string("circuit.editor.length_invalid", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if isUsageLockedAfterApply {
                    Label(
                        L10n.string("track.day.form.circuit_locked_after_apply", language: activeLanguage),
                        systemImage: "lock.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            if canAddTypedCircuit {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Toggle(
                        L10n.string("track.day.form.add_to_circuits", language: activeLanguage),
                        isOn: $addTypedCircuitToDatabase
                    )
                    Text(L10n.string("track.day.form.add_to_circuits_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !suggestedCircuits.isEmpty {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("track.day.form.recent_circuits", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: OverstintSpacing.sm) {
                            ForEach(suggestedCircuits, id: \.self) { circuit in
                                let isSelected = trimmedCircuitName.caseInsensitiveCompare(circuit) == .orderedSame
                                Button {
                                    applyRecentCircuit(circuit)
                                } label: {
                                    OverstintPillBadge(
                                        verbatim: circuit,
                                        systemImage: "flag.checkered",
                                        tint: isSelected ? .purple : .secondary
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(isUsageLockedAfterApply)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            DatePicker(
                L10n.string("track.day.form.date_label", language: activeLanguage),
                selection: $date,
                displayedComponents: .date
            )
        } header: {
            Text(L10n.string("track.day.form.section.circuit_date", language: activeLanguage))
        }
    }

    private var conditionsSection: some View {
        Section {
            Picker(
                L10n.string("track.day.form.weather_label", language: activeLanguage),
                selection: $weatherCondition
            ) {
                ForEach(TrackWeather.allCases, id: \.self) { weather in
                    Label(
                        L10n.string(weather.localizationKey, language: activeLanguage),
                        systemImage: weatherSymbol(for: weather)
                    )
                    .tag(weather)
                }
            }

            numericInputRow(
                labelKey: "track.day.form.ambient_temp_label",
                placeholderKey: "track.day.form.temp_placeholder",
                unitText: temperatureUnitSymbol,
                text: $ambientTempText,
                isValid: parsedAmbientTempC.isValid
            )

            numericInputRow(
                labelKey: "track.day.form.track_temp_label",
                placeholderKey: "track.day.form.temp_placeholder",
                unitText: temperatureUnitSymbol,
                text: $trackTempText,
                isValid: parsedTrackTempC.isValid
            )
        } header: {
            Text(L10n.string("track.day.form.section.conditions", language: activeLanguage))
        }
    }

    private var usageAndSetupSection: some View {
        Section {
            if isUsageLockedAfterApply {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    LabeledContent(L10n.string("track.day.form.usage_label", language: activeLanguage)) {
                        Text(
                            OverstintFormatters.counter(
                                trackDayToEdit?.trackUsageAmount ?? 0,
                                unit: vehicle.usageUnit,
                                language: activeLanguage
                            )
                        )
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    Label(
                        L10n.string("track.day.usage_locked_after_apply", language: activeLanguage),
                        systemImage: "lock.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } else {
                if canCompute {
                    Toggle(
                        L10n.string("track.day.form.usage_manual_toggle", language: activeLanguage),
                        isOn: $isManualUsage
                    )
                }

                if isManualUsageEffective {
                    numericInputRow(
                        labelKey: "track.day.form.usage_label",
                        placeholderKey: "track.day.form.usage_placeholder",
                        unitText: usageUnitSymbol,
                        text: $trackUsageText,
                        isValid: parsedTrackUsage.isValid
                    )

                    if !canCompute {
                        Text(L10n.string(forcedManualHintKey, language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        LabeledContent(L10n.string("track.day.form.usage_label", language: activeLanguage)) {
                            Text(
                                OverstintFormatters.counter(
                                    displayedComputedUsage,
                                    unit: vehicle.usageUnit,
                                    language: activeLanguage
                                )
                            )
                            .font(.body.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                        }

                        Text(L10n.string(computedUsageHintKey, language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Picker(
                L10n.string("track.day.form.setup_picker_label", language: activeLanguage),
                selection: $appliedSetupID
            ) {
                Text(L10n.string("common.none", language: activeLanguage))
                    .tag(Optional<UUID>.none)

                ForEach(sortedSetups, id: \.id) { setup in
                    Text(setupOptionTitle(setup))
                        .tag(Optional<UUID>.some(setup.id))
                }
            }

            if isCreating && isManualUsageEffective && parsedTrackUsage.isValid && parsedTrackUsage.value > 0 {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Toggle(
                        L10n.string("track.day.form.apply_wear_toggle", language: activeLanguage),
                        isOn: $applyWearOnSave
                    )

                    Text(L10n.string("track.day.form.apply_wear_hint", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.string("track.day.form.section.usage_setup", language: activeLanguage))
        }
    }

    private var costsAndNotesSection: some View {
        Section {
            numericInputRow(
                labelKey: "track.day.form.registration_cost_label",
                placeholderKey: "track.day.form.cost_placeholder",
                unitText: activeCurrencyCode,
                text: $registrationCostText,
                isValid: parsedRegistrationCost.isValid
            )

            numericInputRow(
                labelKey: "track.day.form.logistics_cost_label",
                placeholderKey: "track.day.form.cost_placeholder",
                unitText: activeCurrencyCode,
                text: $logisticsCostText,
                isValid: parsedLogisticsCost.isValid
            )

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("track.day.form.notes_label", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField(
                    L10n.string("track.day.form.notes_placeholder", language: activeLanguage),
                    text: $notes,
                    axis: .vertical
                )
                .lineLimit(3...6)
            }
        } header: {
            Text(L10n.string("track.day.form.section.costs_notes", language: activeLanguage))
        }
    }

    // MARK: - Subview Helpers

    private func numericInputRow(
        labelKey: String,
        placeholderKey: String,
        unitText: String,
        text: Binding<String>,
        isValid: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            LabeledContent(L10n.string(labelKey, language: activeLanguage)) {
                HStack(spacing: OverstintSpacing.sm) {
                    TextField(
                        L10n.string(placeholderKey, language: activeLanguage),
                        text: text
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(minWidth: 84)

                    Text(unitText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            if !isValid {
                Text(L10n.string("track.day.form.invalid_number_hint", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var layoutSelection: Binding<String?> {
        Binding(
            get: {
                guard let id = circuitLayoutID,
                      selectedCircuit?.layouts.contains(where: { $0.id == id }) == true else { return nil }
                return id
            },
            set: { newID in
                circuitLayoutID = newID
                if let layout = selectedCircuit?.layouts.first(where: { $0.id == newID }) {
                    lengthText = lengthFieldText(layout.lengthMeters)
                }
            }
        )
    }

    private func lengthFieldText(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters > 0 else { return "" }
        return NumberFieldText.format(meters / 1000.0, language: activeLanguage, maxFractionDigits: 3)
    }

    private func applyCircuitSelection(_ selection: CircuitSelection) {
        circuitID = selection.circuitID
        circuitLayoutID = selection.layoutID
        lengthText = lengthFieldText(selection.lengthMeters)
        lastAppliedCircuitName = selection.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        circuitName = selection.displayName
    }

    private func applyRecentCircuit(_ name: String) {
        let latest = orderedTrackDays.first {
            $0.circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(name) == .orderedSame
        }
        circuitID = latest?.circuitID
        circuitLayoutID = latest?.circuitLayoutID
        lengthText = lengthFieldText(latest?.circuitLengthMeters)
        lastAppliedCircuitName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        circuitName = name
    }

    private func clearCircuitIdentityIfRenamed(_ newName: String) {
        guard circuitID != nil else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != lastAppliedCircuitName else { return }
        circuitID = nil
        circuitLayoutID = nil
    }

    private func setupOptionTitle(_ setup: VehicleSetup) -> String {
        var tags: [String] = []
        if setup.isRoadBaseline {
            tags.append(L10n.string("track.setup.baseline_badge", language: activeLanguage))
        }
        if setup.id == vehicle.activeSetupID {
            tags.append(L10n.string("common.active", language: activeLanguage))
        }
        guard !tags.isEmpty else {
            return setup.name
        }
        return "\(setup.name) (\(tags.joined(separator: " • ")))"
    }

    private func weatherSymbol(for weather: TrackWeather) -> String {
        switch weather {
        case .sunny: "sun.max.fill"
        case .cloudy: "cloud.fill"
        case .damp: "cloud.drizzle.fill"
        case .wet: "cloud.rain.fill"
        }
    }

    // MARK: - Initialization & Unit Conversion

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true
        addTypedCircuitToDatabase = CircuitDirectory.addsTypedCircuitByDefault(isEditingExistingDay: trackDayToEdit != nil)

        if let existing = trackDayToEdit {
            lastAppliedCircuitName = existing.circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
            circuitName = existing.circuitName
            circuitID = existing.circuitID
            circuitLayoutID = existing.circuitLayoutID
            lengthText = lengthFieldText(existing.circuitLengthMeters)
            date = existing.date
            weatherCondition = existing.weatherCondition
            ambientTempText = existing.ambientTempC.map {
                formatEditableNumber(
                    OverstintFormatters.convertTemperatureFromCelsius($0, to: activeTemperatureUnit),
                    maxFractionDigits: 1
                )
            } ?? ""
            trackTempText = existing.trackTempC.map {
                formatEditableNumber(
                    OverstintFormatters.convertTemperatureFromCelsius($0, to: activeTemperatureUnit),
                    maxFractionDigits: 1
                )
            } ?? ""
            trackUsageText = existing.trackUsageAmount > 0
                ? formatEditableNumber(existing.trackUsageAmount, maxFractionDigits: 1)
                : ""
            if let existingSetupID = existing.appliedSetupID,
               vehicle.setups.contains(where: { $0.id == existingSetupID }) {
                appliedSetupID = existingSetupID
            } else {
                appliedSetupID = nil
            }
            registrationCostText = existing.registrationCost > 0
                ? formatEditableNumber(existing.registrationCost, maxFractionDigits: 2)
                : ""
            logisticsCostText = existing.logisticsCost > 0
                ? formatEditableNumber(existing.logisticsCost, maxFractionDigits: 2)
                : ""
            notes = existing.notes ?? ""
            applyWearOnSave = false
            isManualUsage = TrackEngine.initialManualUsage(
                unit: vehicle.usageUnit,
                storedOverride: existing.usageManualOverride,
                storedLengthMeters: existing.circuitLengthMeters,
                usageAmount: existing.trackUsageAmount,
                lapCounts: existing.sessions.map(\.lapCount),
                durationMinutes: existing.sessions.map(\.durationMinutes)
            )
        } else {
            isManualUsage = false
            if let activeID = vehicle.activeSetupID,
               vehicle.setups.contains(where: { $0.id == activeID }) {
                appliedSetupID = activeID
            } else {
                appliedSetupID = nil
            }
        }
    }

    private func convertVisibleTemperatures(
        from oldUnit: TemperatureUnitPreference,
        to newUnit: TemperatureUnitPreference
    ) {
        guard didInitialize, oldUnit != newUnit else { return }
        ambientTempText = convertedTemperatureString(ambientTempText, from: oldUnit, to: newUnit)
        trackTempText = convertedTemperatureString(trackTempText, from: oldUnit, to: newUnit)
    }

    private func convertedTemperatureString(
        _ raw: String,
        from oldUnit: TemperatureUnitPreference,
        to newUnit: TemperatureUnitPreference
    ) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let parsed = DashboardEngine.parseCounterInput(trimmed, locale: locale),
              parsed.isFinite,
              parsed >= 0 else {
            return raw
        }
        let celsius = OverstintFormatters.convertTemperatureToCelsius(parsed, from: oldUnit)
        let converted = OverstintFormatters.convertTemperatureFromCelsius(celsius, to: newUnit)
        guard converted.isFinite, converted >= 0 else {
            return raw
        }
        return formatEditableNumber(converted, maxFractionDigits: 1)
    }

    private func parseOptionalNonNegativeDecimal(_ raw: String) -> (value: Double?, isValid: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, true)
        }
        guard let parsed = DashboardEngine.parseCounterInput(trimmed, locale: locale),
              parsed.isFinite,
              parsed >= 0 else {
            return (nil, false)
        }
        return (parsed, true)
    }

    private func formatEditableNumber(_ value: Double, maxFractionDigits: Int) -> String {
        max(0, value).formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(0...maxFractionDigits))
                .locale(locale)
        )
    }

    // MARK: - Persistence

    private func saveTrackDay() {
        guard canSave else { return }
        isSaving = true

        let cleanedCircuit = trimmedCircuitName
        let ambientC = parsedAmbientTempC.value
        let trackC = parsedTrackTempC.value
        let usageAmount = parsedTrackUsage.value
        let isManual = isManualUsageEffective
        let lengthMeters = parsedLength.value
        let regCost = parsedRegistrationCost.value
        let logCost = parsedLogisticsCost.value
        let cleanedNotes = sanitizedOptional(notes)
        var savedCircuitID = circuitID
        var savedLayoutID = circuitLayoutID
        if canAddTypedCircuit, addTypedCircuitToDatabase, let lengthMeters {
            do {
                let created = try CircuitStore.createFromTypedCircuit(
                    name: cleanedCircuit,
                    lengthMeters: lengthMeters,
                    layoutName: L10n.string("circuit.layout.full", language: activeLanguage),
                    in: modelContext
                )
                savedCircuitID = created.circuitID
                savedLayoutID = created.layoutID
            } catch {
                modelContext.rollback()
                isSaving = false
                saveErrorMessage = L10n.string("track.day.form.error_save_message", language: activeLanguage)
                isShowingSaveError = true
                return
            }
        }

        let savedTrackDay: TrackDay
        if let existing = trackDayToEdit {
            existing.circuitName = cleanedCircuit
            if !existing.multiplierApplied {
                existing.circuitID = savedCircuitID
                existing.circuitLayoutID = savedLayoutID
                existing.circuitLengthMeters = lengthMeters
            }
            existing.date = date
            existing.weatherCondition = weatherCondition
            existing.ambientTempC = ambientC
            existing.trackTempC = trackC
            if !existing.multiplierApplied {
                existing.trackUsageAmount = usageAmount
                existing.usageManualOverride = isManual
                if !isManual {
                    _ = TrackEngine.refreshComputedTrackUsage(existing, unit: vehicle.usageUnit)
                }
            }
            existing.appliedSetupID = appliedSetupID
            existing.registrationCost = regCost
            existing.logisticsCost = logCost
            existing.notes = cleanedNotes
            savedTrackDay = existing
        } else {
            let newTrackDay = TrackDay(
                vehicle: vehicle,
                circuitName: cleanedCircuit,
                date: date,
                trackUsageAmount: usageAmount,
                ambientTempC: ambientC,
                trackTempC: trackC,
                weatherCondition: weatherCondition,
                appliedSetupID: appliedSetupID,
                registrationCost: regCost,
                logisticsCost: logCost,
                multiplierApplied: false,
                notes: cleanedNotes,
                circuitID: savedCircuitID,
                circuitLayoutID: savedLayoutID,
                circuitLengthMeters: lengthMeters,
                usageManualOverride: isManual
            )
            if !isManual {
                _ = TrackEngine.refreshComputedTrackUsage(newTrackDay, unit: vehicle.usageUnit)
            }
            modelContext.insert(newTrackDay)
            vehicle.trackDays.append(newTrackDay)

            if applyWearOnSave && isManual && usageAmount > 0 {
                TrackEngine.applyTrackDay(newTrackDay, to: vehicle)
            }
            savedTrackDay = newTrackDay
        }

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            isSaving = false
            saveErrorMessage = L10n.string("track.day.form.error_save_message", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        NotificationScheduler.triggerReschedule(
            in: modelContext,
            preferences: resolvedPreferences,
            language: activeLanguage
        )

        didSaveTrigger += 1
        onSaved?(savedTrackDay)
        dismiss()
    }

    private func sanitizedOptional(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
