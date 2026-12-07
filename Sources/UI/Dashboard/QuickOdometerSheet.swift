import SwiftData
import SwiftUI

/// Modal quick-entry sheet for logging a vehicle's odometer, hour-meter, or cycle counter
/// with live anti-typo validation (regression or unusually large jump) and override confirmation.
struct QuickOdometerSheet: View {
    private struct PendingOdometerOverride {
        let vehicle: Vehicle
        let proposedCounter: Double
        let warning: OdometerWarningKind
    }

    private enum InputValidationState {
        case empty
        case invalidFormat
        case invalidNegativeOrNonFinite
        case valid(Double)
        case warning(Double, OdometerWarningKind)
    }

    let preselectedVehicleID: UUID?
    let onRequestAddVehicle: (@MainActor () -> Void)?
    let onSaved: (@MainActor (Vehicle) -> Void)?

    @Query(sort: \Vehicle.createdAt, order: .reverse) private var vehicles: [Vehicle]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var selectedVehicleID: UUID?
    @State private var counterInputText: String = ""
    @State private var recordedAt: Date = .now
    @State private var note: String = ""
    @State private var hasInitializedSelection: Bool = false
    @State private var pendingOverride: PendingOdometerOverride?
    @State private var didSaveTrigger: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""

    @FocusState private var isCounterFieldFocused: Bool

    /// Creates the quick odometer update sheet with optional vehicle preselection and lifecycle hooks.
    init(
        preselectedVehicleID: UUID? = nil,
        onRequestAddVehicle: (@MainActor () -> Void)? = nil,
        onSaved: (@MainActor (Vehicle) -> Void)? = nil
    ) {
        self.preselectedVehicleID = preselectedVehicleID
        self.onRequestAddVehicle = onRequestAddVehicle
        self.onSaved = onSaved
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var selectedVehicle: Vehicle? {
        if let selectedVehicleID,
           let matched = vehicles.first(where: { $0.id == selectedVehicleID }) {
            return matched
        }
        return vehicles.first
    }

    private var trimmedInput: String {
        counterInputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedCounter: Double? {
        DashboardEngine.parseCounterInput(counterInputText, locale: locale)
    }

    private func validationState(for vehicle: Vehicle) -> InputValidationState {
        guard !trimmedInput.isEmpty else {
            return .empty
        }
        guard let parsed = parsedCounter else {
            return .invalidFormat
        }
        switch DashboardEngine.validateOdometerUpdate(
            currentCounter: vehicle.currentCounter,
            proposedCounter: parsed,
            unit: vehicle.usageUnit
        ) {
        case .valid:
            return .valid(parsed)
        case let .warning(kind):
            return .warning(parsed, kind)
        case .invalidNegativeOrNonFinite:
            return .invalidNegativeOrNonFinite
        }
    }

    private var canSubmit: Bool {
        guard let vehicle = selectedVehicle else { return false }
        switch validationState(for: vehicle) {
        case .valid, .warning:
            return true
        case .empty, .invalidFormat, .invalidNegativeOrNonFinite:
            return false
        }
    }

    private var vehiclePickerBinding: Binding<UUID> {
        Binding(
            get: { selectedVehicle?.id ?? vehicles.first?.id ?? UUID() },
            set: { newID in
                guard selectedVehicleID != newID else { return }
                selectedVehicleID = newID
                if let nextVehicle = vehicles.first(where: { $0.id == newID }) {
                    counterInputText = formattedInputValue(nextVehicle.currentCounter)
                }
            }
        )
    }

    private var overrideConfirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingOverride != nil },
            set: { isPresented in
                if !isPresented {
                    pendingOverride = nil
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if vehicles.isEmpty {
                    emptyStateView
                } else if let vehicle = selectedVehicle {
                    odometerForm(for: vehicle)
                }
            }
            .navigationTitle(L10n.string("odometer.nav_title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }

                if !vehicles.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.string("common.save", language: activeLanguage)) {
                            handleSaveTapped()
                        }
                        .fontWeight(.semibold)
                        .disabled(!canSubmit)
                    }

                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(L10n.string("common.done", language: activeLanguage)) {
                            isCounterFieldFocused = false
                        }
                    }
                }
            }
            .onAppear(perform: initializeSelectionIfNeeded)
            .onChange(of: vehicles.map(\.id)) { _, _ in
                handleVehiclesChanged()
            }
            .sensoryFeedback(.success, trigger: didSaveTrigger)
            .confirmationDialog(
                L10n.string("odometer.override.title", language: activeLanguage),
                isPresented: overrideConfirmationBinding,
                titleVisibility: .visible,
                presenting: pendingOverride
            ) { override in
                Button(L10n.string("odometer.override.confirm", language: activeLanguage)) {
                    performSave(vehicle: override.vehicle, newCounter: override.proposedCounter)
                }
                Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {
                    pendingOverride = nil
                }
            } message: { override in
                Text(overrideMessage(for: override))
            }
            .alert(
                L10n.string("odometer.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
    }

    // MARK: - Subviews

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                L10n.string("odometer.empty.title", language: activeLanguage),
                systemImage: "gauge.with.dots.needle.67percent"
            )
        } description: {
            Text(L10n.string("odometer.empty.subtitle", language: activeLanguage))
        } actions: {
            if let onRequestAddVehicle {
                Button {
                    onRequestAddVehicle()
                } label: {
                    Label(
                        L10n.string("odometer.empty.add_vehicle_cta", language: activeLanguage),
                        systemImage: "plus.circle.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func odometerForm(for vehicle: Vehicle) -> some View {
        Form {
            vehicleSection(for: vehicle)
            newReadingSection(for: vehicle)
            detailsSection
        }
    }

    private func vehicleSection(for vehicle: Vehicle) -> some View {
        Section(L10n.string("odometer.section.vehicle", language: activeLanguage)) {
            if vehicles.count > 1 {
                Picker(
                    L10n.string("odometer.field.vehicle_picker", language: activeLanguage),
                    selection: vehiclePickerBinding
                ) {
                    ForEach(vehicles) { item in
                        Text(displayName(for: item))
                            .tag(item.id)
                    }
                }
            } else {
                HStack(spacing: OverstintSpacing.sm) {
                    Text(displayName(for: vehicle))
                        .font(.headline)
                    Spacer()
                    Text(L10n.string(vehicle.type.localizationKey, language: activeLanguage))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            LabeledContent(L10n.string("odometer.field.current_reading", language: activeLanguage)) {
                Text(
                    OverstintFormatters.counter(
                        vehicle.currentCounter,
                        unit: vehicle.usageUnit,
                        language: activeLanguage
                    )
                )
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            }

            if vehicle.isInSeasonalStorage {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    OverstintPillBadge(
                        titleKey: "badge.seasonal_storage",
                        systemImage: "snowflake",
                        tint: .blue
                    )
                    Text(L10n.string("odometer.seasonal_storage_note", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
            }
        }
    }

    private func newReadingSection(for vehicle: Vehicle) -> some View {
        Section(L10n.string("odometer.section.new_reading", language: activeLanguage)) {
            HStack(spacing: OverstintSpacing.sm) {
                TextField(
                    L10n.string("odometer.field.new_reading_placeholder", language: activeLanguage),
                    text: $counterInputText
                )
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .keyboardType(.decimalPad)
                .focused($isCounterFieldFocused)

                Text(L10n.string(vehicle.usageUnit.shortUnitLocalizationKey, language: activeLanguage))
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, OverstintSpacing.xs)

            quickIncrementRow(for: vehicle)

            validationFeedbackView(for: vehicle)
        }
    }

    private func quickIncrementRow(for vehicle: Vehicle) -> some View {
        let increments = quickIncrements(for: vehicle.usageUnit)
        let accentColor = Color(hex: vehicle.accentHexColor)
        let unitSymbol = L10n.string(
            vehicle.usageUnit.shortUnitLocalizationKey,
            language: activeLanguage
        )

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OverstintSpacing.sm) {
                ForEach(increments, id: \.self) { increment in
                    let incrementText = increment.formatted(
                        .number
                            .grouping(.never)
                            .precision(.fractionLength(0...1))
                            .locale(locale)
                    )
                    Button {
                        applyQuickIncrement(increment, for: vehicle)
                    } label: {
                        Text("+\(incrementText) \(unitSymbol)")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(accentColor)
                }
            }
            .padding(.vertical, OverstintSpacing.xs)
        }
        .accessibilityLabel(L10n.string("odometer.quick_add.label", language: activeLanguage))
    }

    @ViewBuilder
    private func validationFeedbackView(for vehicle: Vehicle) -> some View {
        switch validationState(for: vehicle) {
        case .empty:
            Label(
                L10n.string("odometer.error.enter_reading", language: activeLanguage),
                systemImage: "info.circle"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)

        case .invalidFormat:
            Label(
                L10n.string("odometer.error.invalid_number", language: activeLanguage),
                systemImage: "exclamationmark.circle.fill"
            )
            .font(.subheadline)
            .foregroundStyle(.red)

        case .invalidNegativeOrNonFinite:
            Label(
                L10n.string("odometer.error.negative_value", language: activeLanguage),
                systemImage: "exclamationmark.circle.fill"
            )
            .font(.subheadline)
            .foregroundStyle(.red)

        case let .warning(_, warningKind):
            warningBanner(for: warningKind, unit: vehicle.usageUnit)

        case let .valid(proposed):
            if proposed > vehicle.currentCounter {
                let delta = proposed - vehicle.currentCounter
                let formattedDelta = OverstintFormatters.counter(
                    delta,
                    unit: vehicle.usageUnit,
                    language: activeLanguage
                )
                Label(
                    L10n.format(
                        "odometer.delta.increase_format",
                        language: activeLanguage,
                        formattedDelta
                    ),
                    systemImage: "arrow.up.right.circle.fill"
                )
                .font(.subheadline)
                .foregroundStyle(.green)
            } else {
                Label(
                    L10n.string("odometer.delta.unchanged", language: activeLanguage),
                    systemImage: "checkmark.circle"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func warningBanner(for warningKind: OdometerWarningKind, unit: UsageUnit) -> some View {
        let message: String
        let tint: Color

        switch warningKind {
        case let .regression(delta):
            let formattedDelta = OverstintFormatters.counter(
                delta,
                unit: unit,
                language: activeLanguage
            )
            message = L10n.format(
                "odometer.warning.regression",
                language: activeLanguage,
                formattedDelta
            )
            tint = .orange

        case let .unusuallyLargeJump(delta, _):
            let formattedDelta = OverstintFormatters.counter(
                delta,
                unit: unit,
                language: activeLanguage
            )
            message = L10n.format(
                "odometer.warning.large_jump",
                language: activeLanguage,
                formattedDelta
            )
            tint = .orange
        }

        return HStack(alignment: .top, spacing: OverstintSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(OverstintSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                .fill(tint.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: OverstintSpacing.controlCornerRadius, style: .continuous)
                .strokeBorder(tint.opacity(0.35), lineWidth: 1)
        )
    }

    private var detailsSection: some View {
        Section(L10n.string("odometer.section.details", language: activeLanguage)) {
            DatePicker(
                L10n.string("odometer.field.recorded_at", language: activeLanguage),
                selection: $recordedAt,
                displayedComponents: [.date, .hourAndMinute]
            )

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("odometer.field.note_label", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(
                    L10n.string("odometer.field.note_placeholder", language: activeLanguage),
                    text: $note,
                    axis: .vertical
                )
                .lineLimit(1...3)
                .accessibilityLabel(L10n.string("odometer.field.note_label", language: activeLanguage))
            }
        }
    }

    // MARK: - Helpers & Actions

    private func displayName(for vehicle: Vehicle) -> String {
        let trimmed = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return L10n.string(vehicle.type.localizationKey, language: activeLanguage)
    }

    private func quickIncrements(for unit: UsageUnit) -> [Double] {
        switch unit {
        case .kilometers, .miles:
            [10, 50, 100]
        case .hours, .cycles:
            [1, 5, 10]
        }
    }

    private func formattedInputValue(_ value: Double) -> String {
        max(0, value).formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(0...2))
                .locale(locale)
        )
    }

    private func initializeSelectionIfNeeded() {
        guard !hasInitializedSelection else { return }
        guard !vehicles.isEmpty else { return }
        hasInitializedSelection = true

        let targetVehicle: Vehicle
        if let preselectedVehicleID,
           let matched = vehicles.first(where: { $0.id == preselectedVehicleID }) {
            targetVehicle = matched
        } else {
            targetVehicle = vehicles[0]
        }

        selectedVehicleID = targetVehicle.id
        counterInputText = formattedInputValue(targetVehicle.currentCounter)
        isCounterFieldFocused = true
    }

    private func handleVehiclesChanged() {
        guard hasInitializedSelection else {
            initializeSelectionIfNeeded()
            return
        }

        guard let firstVehicle = vehicles.first else {
            selectedVehicleID = nil
            counterInputText = ""
            pendingOverride = nil
            return
        }

        if let currentID = selectedVehicleID,
           !vehicles.contains(where: { $0.id == currentID }) {
            selectedVehicleID = firstVehicle.id
            counterInputText = formattedInputValue(firstVehicle.currentCounter)
            pendingOverride = nil
        }
    }

    private func applyQuickIncrement(_ increment: Double, for vehicle: Vehicle) {
        let baseValue: Double
        if let parsed = parsedCounter, parsed.isFinite, parsed >= 0 {
            baseValue = parsed
        } else {
            baseValue = max(0, vehicle.currentCounter)
        }
        counterInputText = formattedInputValue(baseValue + increment)
    }

    private func handleSaveTapped() {
        guard let vehicle = selectedVehicle else { return }
        switch validationState(for: vehicle) {
        case let .valid(proposed):
            performSave(vehicle: vehicle, newCounter: proposed)
        case let .warning(proposed, warningKind):
            isCounterFieldFocused = false
            pendingOverride = PendingOdometerOverride(
                vehicle: vehicle,
                proposedCounter: proposed,
                warning: warningKind
            )
        case .empty, .invalidFormat, .invalidNegativeOrNonFinite:
            break
        }
    }

    private func performSave(vehicle: Vehicle, newCounter: Double) {
        isCounterFieldFocused = false
        pendingOverride = nil

        guard DashboardEngine.applyOdometerUpdate(
            vehicle: vehicle,
            newCounter: newCounter,
            recordedAt: recordedAt,
            note: note,
            in: modelContext
        ) != nil else {
            saveErrorMessage = L10n.string("odometer.error.negative_value", language: activeLanguage)
            isShowingSaveError = true
            return
        }

        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            didSaveTrigger.toggle()
            onSaved?(vehicle)
            dismiss()
        } catch {
            saveErrorMessage = L10n.string("odometer.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }

    private func overrideMessage(for override: PendingOdometerOverride) -> String {
        let formattedProposed = OverstintFormatters.counter(
            override.proposedCounter,
            unit: override.vehicle.usageUnit,
            language: activeLanguage
        )
        switch override.warning {
        case let .regression(delta):
            let formattedDelta = OverstintFormatters.counter(
                delta,
                unit: override.vehicle.usageUnit,
                language: activeLanguage
            )
            return L10n.format(
                "odometer.override.regression_message",
                language: activeLanguage,
                formattedProposed,
                formattedDelta
            )

        case let .unusuallyLargeJump(delta, _):
            let formattedDelta = OverstintFormatters.counter(
                delta,
                unit: override.vehicle.usageUnit,
                language: activeLanguage
            )
            return L10n.format(
                "odometer.override.large_jump_message",
                language: activeLanguage,
                formattedProposed,
                formattedDelta
            )
        }
    }
}
