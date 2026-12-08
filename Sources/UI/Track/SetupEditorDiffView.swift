import SwiftData
import SwiftUI
import UIKit

/// Immutable `Sendable` draft mirroring `VehicleSetup` fields for live editing and instant diff preview.
private struct SetupEditorDraft: Sendable, Hashable, Identifiable {
    let id: UUID
    let targetSetupID: UUID?
    let isRoadBaseline: Bool

    var name: String
    var circuitName: String
    var notes: String
    var setAsActiveOnCreate: Bool

    var snapshot: TrackEngine.SetupSnapshot

    init(
        id: UUID = UUID(),
        targetSetupID: UUID? = nil,
        isRoadBaseline: Bool,
        name: String,
        circuitName: String = "",
        notes: String = "",
        setAsActiveOnCreate: Bool = false,
        snapshot: TrackEngine.SetupSnapshot = TrackEngine.SetupSnapshot()
    ) {
        self.id = id
        self.targetSetupID = targetSetupID
        self.isRoadBaseline = isRoadBaseline
        self.name = name
        self.circuitName = circuitName
        self.notes = notes
        self.setAsActiveOnCreate = setAsActiveOnCreate
        self.snapshot = snapshot
    }

    init(setup: VehicleSetup) {
        self.init(
            id: setup.id,
            targetSetupID: setup.id,
            isRoadBaseline: setup.isRoadBaseline,
            name: setup.name,
            circuitName: setup.circuitName ?? "",
            notes: setup.notes ?? "",
            setAsActiveOnCreate: false,
            snapshot: TrackEngine.SetupSnapshot(setup: setup)
        )
    }

    static func newCircuitDraft(
        template: VehicleSetup?,
        defaultName: String
    ) -> SetupEditorDraft {
        SetupEditorDraft(
            id: UUID(),
            targetSetupID: nil,
            isRoadBaseline: false,
            name: defaultName,
            circuitName: template?.isRoadBaseline == false ? (template?.circuitName ?? "") : "",
            notes: template?.notes ?? "",
            setAsActiveOnCreate: false,
            snapshot: template.map(TrackEngine.SetupSnapshot.init(setup:)) ?? TrackEngine.SetupSnapshot()
        )
    }
}

/// Manages a vehicle's Road Baseline and circuit-specific setups across all 16 diffed parameters
/// (7 suspension, 4 unit-aware target pressures, gearing, and 4 electronics) with instant Setup Diffs.
/// Designed to be pushed inside `VehicleDetailView`'s `NavigationStack` (never creates an inner stack).
struct SetupEditorDiffView: View {
    @Bindable var vehicle: Vehicle

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()
    @State private var newCircuitDraft: SetupEditorDraft?
    @State private var didSaveTrigger: Int = 0
    @State private var isShowingSaveError = false
    @State private var saveErrorMessage = ""

    init(vehicle: Vehicle) {
        self._vehicle = Bindable(wrappedValue: vehicle)
    }

    private var resolvedPreferences: AppPreferences {
        environmentPreferences ?? fallbackPreferences
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var activePressureUnit: TrackEngine.PressureUnitPreference {
        resolvedPreferences.effectivePressureUnit(locale: locale)
    }

    private var roadBaseline: VehicleSetup? {
        vehicle.setups.first(where: \.isRoadBaseline)
    }

    private var activeSetup: VehicleSetup? {
        if let activeID = vehicle.activeSetupID,
           let matched = vehicle.setups.first(where: { $0.id == activeID }) {
            return matched
        }
        return roadBaseline
    }

    private var circuitSetups: [VehicleSetup] {
        vehicle.setups
            .filter { !$0.isRoadBaseline }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var suggestedCircuits: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        let orderedDays = vehicle.trackDays.sorted { $0.date > $1.date }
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

    var body: some View {
        List {
            activeSetupSection
            roadBaselineSection
            circuitSetupsSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.string("track.setup.navigation_title", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newCircuitDraft = SetupEditorDraft.newCircuitDraft(
                        template: activeSetup ?? roadBaseline,
                        defaultName: L10n.string("track.setup.new_circuit_default_name", language: activeLanguage)
                    )
                } label: {
                    Label(
                        L10n.string("track.setup.editor.new_title", language: activeLanguage),
                        systemImage: "plus"
                    )
                }
            }
        }
        .sheet(item: $newCircuitDraft) { draft in
            NavigationStack {
                SetupDetailEditorView(
                    vehicle: vehicle,
                    existingSetup: nil,
                    initialDraft: draft,
                    roadBaseline: roadBaseline,
                    suggestedCircuits: suggestedCircuits,
                    isSheetPresentation: true
                ) {
                    didSaveTrigger += 1
                }
            }
        }
        .sensoryFeedback(.success, trigger: didSaveTrigger)
        .alert(
            L10n.string("track.setup.error_title", language: activeLanguage),
            isPresented: $isShowingSaveError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var activeSetupSection: some View {
        Section {
            if let activeSetup {
                NavigationLink {
                    SetupDetailEditorView(
                        vehicle: vehicle,
                        existingSetup: activeSetup,
                        initialDraft: SetupEditorDraft(setup: activeSetup),
                        roadBaseline: roadBaseline,
                        suggestedCircuits: suggestedCircuits,
                        isSheetPresentation: false
                    ) {
                        didSaveTrigger += 1
                    }
                } label: {
                    activeSetupBannerContent(for: activeSetup)
                }
                .accessibilityHint(L10n.string("accessibility.hint.edit_setup", language: activeLanguage))
            } else {
                Text(L10n.string("common.none", language: activeLanguage))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.string("track.setup.active_banner.title", language: activeLanguage))
        }
    }

    @ViewBuilder
    private func activeSetupBannerContent(for setup: VehicleSetup) -> some View {
        VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
            HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .foregroundStyle(.purple)
                    .accessibilityHidden(true)

                Text(setup.name)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                OverstintPillBadge(
                    titleKey: "common.active",
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                )
            }

            HStack(spacing: OverstintSpacing.sm) {
                if setup.isRoadBaseline {
                    OverstintPillBadge(
                        titleKey: "track.setup.baseline_badge",
                        systemImage: "road.lanes",
                        tint: .blue
                    )
                } else if let circuit = normalizedNonEmpty(setup.circuitName) {
                    OverstintPillBadge(
                        verbatim: circuit,
                        systemImage: "flag.checkered",
                        tint: .secondary
                    )
                }

                if !setup.isRoadBaseline, let roadBaseline {
                    diffSummaryBadge(for: setup, baseline: roadBaseline)
                }
            }
        }
        .padding(.vertical, OverstintSpacing.xs)
    }

    @ViewBuilder
    private var roadBaselineSection: some View {
        Section {
            if let roadBaseline {
                setupRow(roadBaseline, baseline: nil)
            } else {
                VStack(alignment: .leading, spacing: OverstintSpacing.md) {
                    Label(
                        L10n.string("track.setup.baseline_missing.title", language: activeLanguage),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)

                    Text(L10n.string("track.setup.baseline_missing.subtitle", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        createRoadBaseline()
                    } label: {
                        Label(
                            L10n.string("track.setup.create_road_baseline", language: activeLanguage),
                            systemImage: "plus.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                }
                .padding(.vertical, OverstintSpacing.xs)
            }
        } header: {
            Text(L10n.string("track.setup.baseline_section.title", language: activeLanguage))
        }
    }

    @ViewBuilder
    private var circuitSetupsSection: some View {
        Section {
            if circuitSetups.isEmpty {
                ContentUnavailableView {
                    Label(
                        L10n.string("track.setup.circuit_setups.empty_title", language: activeLanguage),
                        systemImage: "slider.horizontal.3"
                    )
                } description: {
                    Text(L10n.string("track.setup.circuit_setups.empty", language: activeLanguage))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, OverstintSpacing.xs)
            } else {
                ForEach(circuitSetups, id: \.id) { setup in
                    setupRow(setup, baseline: roadBaseline)
                }
            }
        } header: {
            Text(L10n.string("track.setup.circuit_setups_section.title", language: activeLanguage))
        }
    }

    // MARK: - Setup Row

    @ViewBuilder
    private func setupRow(_ setup: VehicleSetup, baseline: VehicleSetup?) -> some View {
        let isActive = vehicle.activeSetupID == setup.id

        NavigationLink {
            SetupDetailEditorView(
                vehicle: vehicle,
                existingSetup: setup,
                initialDraft: SetupEditorDraft(setup: setup),
                roadBaseline: roadBaseline,
                suggestedCircuits: suggestedCircuits,
                isSheetPresentation: false
            ) {
                didSaveTrigger += 1
            }
        } label: {
            VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                    Text(setup.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    if isActive {
                        OverstintPillBadge(
                            titleKey: "common.active",
                            systemImage: "checkmark.circle.fill",
                            tint: .green
                        )
                    }
                }

                HStack(spacing: OverstintSpacing.sm) {
                    if setup.isRoadBaseline {
                        OverstintPillBadge(
                            titleKey: "track.setup.baseline_badge",
                            systemImage: "road.lanes",
                            tint: .blue
                        )
                    } else if let circuit = normalizedNonEmpty(setup.circuitName) {
                        OverstintPillBadge(
                            verbatim: circuit,
                            systemImage: "flag.checkered",
                            tint: .secondary
                        )
                    }

                    if !setup.isRoadBaseline, let baseline {
                        diffSummaryBadge(for: setup, baseline: baseline)
                    }
                }
            }
            .padding(.vertical, OverstintSpacing.xs)
        }
        .accessibilityHint(L10n.string("accessibility.hint.edit_setup", language: activeLanguage))
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !isActive {
                Button {
                    setAsActive(setup)
                } label: {
                    Label(
                        L10n.string("track.setup.action.set_active", language: activeLanguage),
                        systemImage: "checkmark.circle.fill"
                    )
                }
                .tint(.green)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !setup.isRoadBaseline {
                Button(role: .destructive) {
                    deleteSetup(setup)
                } label: {
                    Label(
                        L10n.string("common.delete", language: activeLanguage),
                        systemImage: "trash"
                    )
                }
            }

            Button {
                duplicateSetup(setup)
            } label: {
                Label(
                    L10n.string("track.setup.action.duplicate", language: activeLanguage),
                    systemImage: "doc.on.doc"
                )
            }
            .tint(.indigo)
        }
        .contextMenu {
            if !isActive {
                Button {
                    setAsActive(setup)
                } label: {
                    Label(
                        L10n.string("track.setup.action.set_active", language: activeLanguage),
                        systemImage: "checkmark.circle"
                    )
                }
            }

            Button {
                duplicateSetup(setup)
            } label: {
                Label(
                    L10n.string("track.setup.action.duplicate", language: activeLanguage),
                    systemImage: "doc.on.doc"
                )
            }

            if !setup.isRoadBaseline {
                Divider()
                Button(role: .destructive) {
                    deleteSetup(setup)
                } label: {
                    Label(
                        L10n.string("common.delete", language: activeLanguage),
                        systemImage: "trash"
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func diffSummaryBadge(for setup: VehicleSetup, baseline: VehicleSetup) -> some View {
        let diffs = TrackEngine.computeSetupDiff(
            target: setup,
            baseline: baseline,
            pressureUnit: activePressureUnit,
            language: activeLanguage
        )

        if diffs.isEmpty {
            OverstintPillBadge(
                titleKey: "track.setup.matches_baseline",
                systemImage: "equal.circle",
                tint: .secondary
            )
        } else {
            OverstintPillBadge(
                verbatim: L10n.format(
                    "track.setup.diff_count_vs_baseline",
                    language: activeLanguage,
                    Int64(diffs.count)
                ),
                systemImage: "arrow.left.arrow.right",
                tint: .purple
            )
        }
    }

    // MARK: - Persistence Actions

    private func createRoadBaseline() {
        let effectiveMode: TrackUsageMode = vehicle.trackUsageMode == .roadOnly
            ? .mixedRoadAndTrack
            : vehicle.trackUsageMode
        let preset = PresetFactory.makePresets(
            vehicleType: vehicle.type,
            trackUsageMode: effectiveMode,
            usageUnit: vehicle.usageUnit,
            language: activeLanguage
        ).roadBaselineSetup

        let baselineName = preset?.localizedName
            ?? L10n.string("preset.setup.road_baseline", language: activeLanguage)
        let baseline = VehicleSetup(
            vehicle: vehicle,
            name: baselineName,
            isRoadBaseline: true,
            updatedAt: .now
        )
        modelContext.insert(baseline)
        vehicle.setups.append(baseline)
        if vehicle.activeSetupID == nil || !vehicle.setups.contains(where: { $0.id == vehicle.activeSetupID }) {
            vehicle.activeSetupID = baseline.id
        }
        persistChanges()
    }

    private func setAsActive(_ setup: VehicleSetup) {
        vehicle.activeSetupID = setup.id
        persistChanges()
    }

    private func duplicateSetup(_ source: VehicleSetup) {
        let copyName = L10n.format(
            "track.setup.duplicate_name_format",
            language: activeLanguage,
            source.name
        )
        let cloned = VehicleSetup(
            vehicle: vehicle,
            name: copyName,
            circuitName: source.isRoadBaseline ? nil : source.circuitName,
            isRoadBaseline: false,
            forkCompressionClicks: source.forkCompressionClicks,
            forkReboundClicks: source.forkReboundClicks,
            forkPreloadTurns: source.forkPreloadTurns,
            forkHeightMm: source.forkHeightMm,
            shockCompressionClicks: source.shockCompressionClicks,
            shockReboundClicks: source.shockReboundClicks,
            shockPreloadTurns: source.shockPreloadTurns,
            targetColdFrontBar: source.targetColdFrontBar,
            targetColdRearBar: source.targetColdRearBar,
            targetHotFrontBar: source.targetHotFrontBar,
            targetHotRearBar: source.targetHotRearBar,
            frontSprocketTeeth: source.frontSprocketTeeth,
            rearSprocketTeeth: source.rearSprocketTeeth,
            engineMap: source.engineMap,
            tractionControlLevel: source.tractionControlLevel,
            engineBrakeLevel: source.engineBrakeLevel,
            antiWheelieLevel: source.antiWheelieLevel,
            notes: source.notes,
            updatedAt: .now
        )
        modelContext.insert(cloned)
        vehicle.setups.append(cloned)
        persistChanges()
    }

    private func deleteSetup(_ setup: VehicleSetup) {
        guard !setup.isRoadBaseline else { return }
        if vehicle.activeSetupID == setup.id {
            vehicle.activeSetupID = roadBaseline?.id
        }
        vehicle.setups.removeAll { $0.id == setup.id }
        modelContext.delete(setup)
        persistChanges()
    }

    private func persistChanges() {
        do {
            try modelContext.save()
            didSaveTrigger += 1
        } catch {
            saveErrorMessage = error.localizedDescription
            isShowingSaveError = true
        }
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

// MARK: - Setup Detail Editor & Live Setup Diff

/// Full 16-parameter setup editor displaying an instant localized Setup Diff card vs. Road Baseline.
private struct SetupDetailEditorView: View {
    @Bindable var vehicle: Vehicle
    let existingSetup: VehicleSetup?
    let roadBaseline: VehicleSetup?
    let suggestedCircuits: [String]
    let isSheetPresentation: Bool
    let onSaved: @MainActor () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(AppPreferences.self) private var environmentPreferences: AppPreferences?

    @State private var fallbackPreferences = AppPreferences()
    @State private var draft: SetupEditorDraft
    @State private var didSaveTrigger: Int = 0
    @State private var isShowingSagCalculator = false
    @State private var isShowingCircuitPicker = false
    @State private var isShowingSaveError = false
    @State private var saveErrorMessage = ""

    private var shareableSetupText: String {
        TrackEngine.formatSetupShareText(
            vehicleName: vehicle.name,
            setupName: draft.name,
            circuitName: draft.circuitName,
            snapshot: draft.snapshot,
            baseline: draft.isRoadBaseline ? nil : roadBaseline.map(TrackEngine.SetupSnapshot.init(setup:)),
            pressureUnit: activePressureUnit,
            language: activeLanguage,
            locale: locale
        )
    }

    init(
        vehicle: Vehicle,
        existingSetup: VehicleSetup?,
        initialDraft: SetupEditorDraft,
        roadBaseline: VehicleSetup?,
        suggestedCircuits: [String],
        isSheetPresentation: Bool,
        onSaved: @escaping @MainActor () -> Void
    ) {
        self._vehicle = Bindable(wrappedValue: vehicle)
        self.existingSetup = existingSetup
        self._draft = State(initialValue: initialDraft)
        self.roadBaseline = roadBaseline
        self.suggestedCircuits = suggestedCircuits
        self.isSheetPresentation = isSheetPresentation
        self.onSaved = onSaved
    }

    private var resolvedPreferences: AppPreferences {
        environmentPreferences ?? fallbackPreferences
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var activePressureUnit: TrackEngine.PressureUnitPreference {
        resolvedPreferences.effectivePressureUnit(locale: locale)
    }

    private var pressureUnitSymbol: String {
        L10n.string(activePressureUnit.localizationKey, language: activeLanguage)
    }

    private var pressureStepDisplay: Double {
        0.1
    }

    private var pressureMaxDecimals: Int {
        1
    }

    private var pressureSeedDisplay: Double {
        activePressureUnit == .bar ? 2.0 : 29.0
    }

    private var isCurrentlyActiveSetup: Bool {
        guard let existingSetup else { return false }
        return vehicle.activeSetupID == existingSetup.id
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var liveDiffs: [TrackEngine.SetupDiffItem] {
        guard !draft.isRoadBaseline, let roadBaseline else {
            return []
        }
        return TrackEngine.computeSetupDiff(
            target: draft.snapshot,
            baseline: TrackEngine.SetupSnapshot(setup: roadBaseline),
            pressureUnit: activePressureUnit,
            language: activeLanguage
        )
    }

    var body: some View {
        Form {
            identitySection

            if !draft.isRoadBaseline, roadBaseline != nil {
                instantDiffSection
            }

            suspensionSection
            pressuresSection
            gearingSection
            electronicsSection
            notesAndActivationSection
        }
        .navigationTitle(
            existingSetup == nil
                ? L10n.string("track.setup.editor.new_title", language: activeLanguage)
                : L10n.string("track.setup.editor.edit_title", language: activeLanguage)
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheetPresentation {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareableSetupText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel(L10n.string("track.setup.share_action", language: activeLanguage))
            }

            if existingSetup != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        cloneCurrentSetup()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel(L10n.string("track.setup.clone_action", language: activeLanguage))
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.string("common.save", language: activeLanguage)) {
                    saveSetup(activate: draft.setAsActiveOnCreate, shouldDismiss: true)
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
        .sheet(isPresented: $isShowingSagCalculator) {
            SagCalculatorSheet()
        }
        .sheet(isPresented: $isShowingCircuitPicker) {
            CircuitPickerSheet(mode: .circuitOnly) { selection in
                draft.circuitName = selection.displayName
            }
        }
        .alert(
            L10n.string("track.setup.error_title", language: activeLanguage),
            isPresented: $isShowingSaveError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
    }

    // MARK: - Form Sections

    @ViewBuilder
    private var identitySection: some View {
        Section {
            LabeledContent(L10n.string("track.setup.editor.profile_type", language: activeLanguage)) {
                OverstintPillBadge(
                    titleKey: draft.isRoadBaseline
                        ? "preset.setup.road_baseline"
                        : "track.setup.editor.profile_circuit",
                    systemImage: draft.isRoadBaseline ? "road.lanes" : "flag.checkered",
                    tint: draft.isRoadBaseline ? .blue : .purple
                )
            }

            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(L10n.string("track.setup.editor.name_label", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    L10n.string("track.setup.editor.name_placeholder", language: activeLanguage),
                    text: $draft.name
                )
            }

            if !draft.isRoadBaseline {
                VStack(alignment: .leading, spacing: OverstintSpacing.sm) {
                    Text(L10n.string("track.setup.editor.circuit_label", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField(
                        L10n.string("track.setup.editor.circuit_placeholder", language: activeLanguage),
                        text: $draft.circuitName
                    )

                    Button {
                        isShowingCircuitPicker = true
                    } label: {
                        Label(
                            L10n.string("circuit.picker.choose_button", language: activeLanguage),
                            systemImage: "list.bullet"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    if !suggestedCircuits.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: OverstintSpacing.sm) {
                                ForEach(suggestedCircuits, id: \.self) { circuit in
                                    let isSelected = draft.circuitName
                                        .trimmingCharacters(in: .whitespacesAndNewlines)
                                        .caseInsensitiveCompare(circuit) == .orderedSame
                                    Button {
                                        draft.circuitName = circuit
                                    } label: {
                                        OverstintPillBadge(
                                            verbatim: circuit,
                                            systemImage: "flag.checkered",
                                            tint: isSelected ? .purple : .secondary
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            } else {
                Text(L10n.string("track.setup.editor.baseline_readonly_note", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.string("track.setup.editor.identity_section", language: activeLanguage))
        }
    }

    @ViewBuilder
    private var instantDiffSection: some View {
        Section {
            if liveDiffs.isEmpty {
                HStack(spacing: OverstintSpacing.sm) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(L10n.string("track.setup.matches_baseline", language: activeLanguage))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, OverstintSpacing.xs)
            } else {
                ForEach(liveDiffs) { diff in
                    HStack(alignment: .center, spacing: OverstintSpacing.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(diff.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)

                            Text("\(diff.baselineDisplay) → \(diff.targetDisplay)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: OverstintSpacing.sm)

                        OverstintPillBadge(
                            verbatim: diff.formattedSummary,
                            tint: .purple
                        )
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            HStack {
                Text(L10n.string("track.setup.diff_card.title", language: activeLanguage))
                Spacer()
                if !liveDiffs.isEmpty {
                    OverstintPillBadge(
                        verbatim: L10n.format(
                            "track.setup.diff_card.changes_badge",
                            language: activeLanguage,
                            Int64(liveDiffs.count)
                        ),
                        tint: .purple
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var suspensionSection: some View {
        let clicksUnit = L10n.string("unit.clicks", language: activeLanguage)
        let turnsUnit = L10n.string("unit.turns", language: activeLanguage)
        let mmUnit = L10n.string("unit.mm", language: activeLanguage)

        Section {
            OptionalIntStepperField(
                title: L10n.string("track.diff.fork_compression", language: activeLanguage),
                unitLabel: clicksUnit,
                step: 1,
                minimum: 0,
                seedOnPlus: 1,
                value: $draft.snapshot.forkCompressionClicks,
                language: activeLanguage
            )
            OptionalIntStepperField(
                title: L10n.string("track.diff.fork_rebound", language: activeLanguage),
                unitLabel: clicksUnit,
                step: 1,
                minimum: 0,
                seedOnPlus: 1,
                value: $draft.snapshot.forkReboundClicks,
                language: activeLanguage
            )
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.fork_preload", language: activeLanguage),
                unitLabel: turnsUnit,
                step: 0.5,
                minimum: 0,
                seedOnPlus: 0.5,
                maxFractionDigits: 2,
                unitChangeToken: "turns",
                value: $draft.snapshot.forkPreloadTurns,
                language: activeLanguage
            )
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.fork_height", language: activeLanguage),
                unitLabel: mmUnit,
                step: 0.5,
                minimum: 0,
                seedOnPlus: 0.5,
                maxFractionDigits: 1,
                unitChangeToken: "mm",
                value: $draft.snapshot.forkHeightMm,
                language: activeLanguage
            )
            OptionalIntStepperField(
                title: L10n.string("track.diff.shock_compression", language: activeLanguage),
                unitLabel: clicksUnit,
                step: 1,
                minimum: 0,
                seedOnPlus: 1,
                value: $draft.snapshot.shockCompressionClicks,
                language: activeLanguage
            )
            OptionalIntStepperField(
                title: L10n.string("track.diff.shock_rebound", language: activeLanguage),
                unitLabel: clicksUnit,
                step: 1,
                minimum: 0,
                seedOnPlus: 1,
                value: $draft.snapshot.shockReboundClicks,
                language: activeLanguage
            )
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.shock_preload", language: activeLanguage),
                unitLabel: turnsUnit,
                step: 0.5,
                minimum: 0,
                seedOnPlus: 0.5,
                maxFractionDigits: 2,
                unitChangeToken: "turns",
                value: $draft.snapshot.shockPreloadTurns,
                language: activeLanguage
            )

            Button {
                isShowingSagCalculator = true
            } label: {
                Label(
                    L10n.string("track.sag.open_calculator", language: activeLanguage),
                    systemImage: "ruler"
                )
                .font(.subheadline.weight(.medium))
            }
        } header: {
            Text(L10n.string("track.setup.section.suspension", language: activeLanguage))
        }
    }

    @ViewBuilder
    private var pressuresSection: some View {
        Section {
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.cold_front_pressure", language: activeLanguage),
                unitLabel: pressureUnitSymbol,
                step: pressureStepDisplay,
                minimum: 0,
                seedOnPlus: pressureSeedDisplay,
                maxFractionDigits: pressureMaxDecimals,
                unitChangeToken: activePressureUnit.rawValue,
                value: pressureDisplayBinding(for: $draft.snapshot.targetColdFrontBar),
                language: activeLanguage
            )
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.cold_rear_pressure", language: activeLanguage),
                unitLabel: pressureUnitSymbol,
                step: pressureStepDisplay,
                minimum: 0,
                seedOnPlus: pressureSeedDisplay,
                maxFractionDigits: pressureMaxDecimals,
                unitChangeToken: activePressureUnit.rawValue,
                value: pressureDisplayBinding(for: $draft.snapshot.targetColdRearBar),
                language: activeLanguage
            )
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.hot_front_pressure", language: activeLanguage),
                unitLabel: pressureUnitSymbol,
                step: pressureStepDisplay,
                minimum: 0,
                seedOnPlus: pressureSeedDisplay,
                maxFractionDigits: pressureMaxDecimals,
                unitChangeToken: activePressureUnit.rawValue,
                value: pressureDisplayBinding(for: $draft.snapshot.targetHotFrontBar),
                language: activeLanguage
            )
            OptionalDoubleStepperField(
                title: L10n.string("track.diff.hot_rear_pressure", language: activeLanguage),
                unitLabel: pressureUnitSymbol,
                step: pressureStepDisplay,
                minimum: 0,
                seedOnPlus: pressureSeedDisplay,
                maxFractionDigits: pressureMaxDecimals,
                unitChangeToken: activePressureUnit.rawValue,
                value: pressureDisplayBinding(for: $draft.snapshot.targetHotRearBar),
                language: activeLanguage
            )
        } header: {
            Text(
                L10n.format(
                    "track.setup.section.pressures_format",
                    language: activeLanguage,
                    pressureUnitSymbol
                )
            )
        }
    }

    @ViewBuilder
    private var gearingSection: some View {
        let teethUnit = L10n.string("track.setup.teeth_unit", language: activeLanguage)

        Section {
            OptionalIntStepperField(
                title: L10n.string("track.setup.front_sprocket", language: activeLanguage),
                unitLabel: teethUnit,
                step: 1,
                minimum: 1,
                seedOnPlus: 15,
                value: $draft.snapshot.frontSprocketTeeth,
                language: activeLanguage
            )
            OptionalIntStepperField(
                title: L10n.string("track.setup.rear_sprocket", language: activeLanguage),
                unitLabel: teethUnit,
                step: 1,
                minimum: 1,
                seedOnPlus: 42,
                value: $draft.snapshot.rearSprocketTeeth,
                language: activeLanguage
            )

            if let front = draft.snapshot.frontSprocketTeeth,
               let rear = draft.snapshot.rearSprocketTeeth,
               front > 0,
               rear > 0 {
                let ratio = Double(rear) / Double(front)
                let ratioText = ratio.formatted(.number.precision(.fractionLength(2)).locale(locale))
                LabeledContent(L10n.string("track.diff.sprockets", language: activeLanguage)) {
                    Text("\(front)/\(rear) • \(L10n.format("track.setup.gearing_ratio_format", language: activeLanguage, ratioText))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !draft.isRoadBaseline,
                   let baseFront = roadBaseline?.frontSprocketTeeth,
                   let baseRear = roadBaseline?.rearSprocketTeeth,
                   let comparison = TrackEngine.compareGearing(
                       front: front,
                       rear: rear,
                       baselineFront: baseFront,
                       baselineRear: baseRear
                   ) {
                    let sign = comparison.deltaPercent >= 0 ? "+" : ""
                    let pctText = "\(sign)\(comparison.deltaPercent.formatted(.number.precision(.fractionLength(1)).locale(locale)))%"
                    let directionKey = comparison.deltaPercent >= 0
                        ? "track.gearing.shorter"
                        : "track.gearing.taller"
                    LabeledContent(L10n.string("track.gearing.delta_vs_road", language: activeLanguage)) {
                        Text("\(pctText) (\(L10n.string(directionKey, language: activeLanguage)))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.purple)
                    }
                }
            }
        } header: {
            Text(L10n.string("track.setup.section.gearing", language: activeLanguage))
        }
    }

    @ViewBuilder
    private var electronicsSection: some View {
        Section {
            OptionalTextRow(
                title: L10n.string("track.diff.engine_map", language: activeLanguage),
                placeholder: L10n.string("track.setup.electronics_placeholder", language: activeLanguage),
                value: $draft.snapshot.engineMap,
                language: activeLanguage
            )
            OptionalTextRow(
                title: L10n.string("track.diff.traction_control", language: activeLanguage),
                placeholder: L10n.string("track.setup.electronics_placeholder", language: activeLanguage),
                value: $draft.snapshot.tractionControlLevel,
                language: activeLanguage
            )
            OptionalTextRow(
                title: L10n.string("track.diff.engine_brake", language: activeLanguage),
                placeholder: L10n.string("track.setup.electronics_placeholder", language: activeLanguage),
                value: $draft.snapshot.engineBrakeLevel,
                language: activeLanguage
            )
            OptionalTextRow(
                title: L10n.string("track.diff.anti_wheelie", language: activeLanguage),
                placeholder: L10n.string("track.setup.electronics_placeholder", language: activeLanguage),
                value: $draft.snapshot.antiWheelieLevel,
                language: activeLanguage
            )
        } header: {
            Text(L10n.string("track.setup.section.electronics", language: activeLanguage))
        }
    }

    @ViewBuilder
    private var notesAndActivationSection: some View {
        Section {
            TextField(
                L10n.string("track.setup.notes_placeholder", language: activeLanguage),
                text: $draft.notes,
                axis: .vertical
            )
            .lineLimit(3...6)
        } header: {
            Text(L10n.string("track.setup.section.notes", language: activeLanguage))
        }

        Section {
            if existingSetup != nil {
                if isCurrentlyActiveSetup {
                    Label(
                        L10n.string("track.setup.active_setup_confirmed", language: activeLanguage),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                } else {
                    Button {
                        saveSetup(activate: true, shouldDismiss: false)
                    } label: {
                        Label(
                            L10n.string("track.setup.action.set_active_setup", language: activeLanguage),
                            systemImage: "checkmark.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(!canSave)
                }
            } else {
                Toggle(
                    L10n.string("track.setup.action.set_active_setup", language: activeLanguage),
                    isOn: $draft.setAsActiveOnCreate
                )
            }
        }
    }

    // MARK: - Bindings & Persistence

    private func pressureDisplayBinding(for canonicalBar: Binding<Double?>) -> Binding<Double?> {
        Binding<Double?>(
            get: {
                canonicalBar.wrappedValue.map { bar in
                    let converted = TrackEngine.convertPressureFromBar(bar, to: activePressureUnit)
                    let scale = activePressureUnit == .bar ? 100.0 : 10.0
                    return (converted * scale).rounded() / scale
                }
            },
            set: { newDisplayValue in
                guard let newDisplayValue else {
                    canonicalBar.wrappedValue = nil
                    return
                }
                canonicalBar.wrappedValue = TrackEngine.convertPressureToBar(
                    max(0, newDisplayValue),
                    from: activePressureUnit
                )
            }
        )
    }

    private func cloneCurrentSetup() {
        let copySuffix = L10n.string("track.setup.copy_suffix", language: activeLanguage)
        let cloned = VehicleSetup(
            vehicle: vehicle,
            name: "\(draft.name) (\(copySuffix))",
            circuitName: draft.circuitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.circuitName,
            isRoadBaseline: false,
            forkCompressionClicks: draft.snapshot.forkCompressionClicks,
            forkReboundClicks: draft.snapshot.forkReboundClicks,
            forkPreloadTurns: draft.snapshot.forkPreloadTurns,
            forkHeightMm: draft.snapshot.forkHeightMm,
            shockCompressionClicks: draft.snapshot.shockCompressionClicks,
            shockReboundClicks: draft.snapshot.shockReboundClicks,
            shockPreloadTurns: draft.snapshot.shockPreloadTurns,
            targetColdFrontBar: draft.snapshot.targetColdFrontBar,
            targetColdRearBar: draft.snapshot.targetColdRearBar,
            targetHotFrontBar: draft.snapshot.targetHotFrontBar,
            targetHotRearBar: draft.snapshot.targetHotRearBar,
            frontSprocketTeeth: draft.snapshot.frontSprocketTeeth,
            rearSprocketTeeth: draft.snapshot.rearSprocketTeeth,
            engineMap: draft.snapshot.engineMap,
            tractionControlLevel: draft.snapshot.tractionControlLevel,
            engineBrakeLevel: draft.snapshot.engineBrakeLevel,
            antiWheelieLevel: draft.snapshot.antiWheelieLevel,
            notes: draft.notes
        )
        modelContext.insert(cloned)
        vehicle.setups.append(cloned)
        do {
            try modelContext.save()
            didSaveTrigger += 1
            onSaved()
            dismiss()
        } catch {
            saveErrorMessage = error.localizedDescription
            isShowingSaveError = true
        }
    }

    private func saveSetup(activate: Bool, shouldDismiss: Bool) {
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedCircuit = normalizedNonEmpty(draft.circuitName)
        let trimmedNotes = normalizedNonEmpty(draft.notes)

        let targetSetup: VehicleSetup
        if let existingSetup {
            targetSetup = existingSetup
        } else {
            let created = VehicleSetup(
                vehicle: vehicle,
                name: trimmedName,
                circuitName: draft.isRoadBaseline ? nil : trimmedCircuit,
                isRoadBaseline: draft.isRoadBaseline,
                updatedAt: .now
            )
            modelContext.insert(created)
            vehicle.setups.append(created)
            targetSetup = created
        }

        targetSetup.name = trimmedName
        targetSetup.circuitName = targetSetup.isRoadBaseline ? nil : trimmedCircuit
        targetSetup.forkCompressionClicks = draft.snapshot.forkCompressionClicks
        targetSetup.forkReboundClicks = draft.snapshot.forkReboundClicks
        targetSetup.forkPreloadTurns = draft.snapshot.forkPreloadTurns
        targetSetup.forkHeightMm = draft.snapshot.forkHeightMm
        targetSetup.shockCompressionClicks = draft.snapshot.shockCompressionClicks
        targetSetup.shockReboundClicks = draft.snapshot.shockReboundClicks
        targetSetup.shockPreloadTurns = draft.snapshot.shockPreloadTurns
        targetSetup.targetColdFrontBar = sanitizedPositivePressure(draft.snapshot.targetColdFrontBar)
        targetSetup.targetColdRearBar = sanitizedPositivePressure(draft.snapshot.targetColdRearBar)
        targetSetup.targetHotFrontBar = sanitizedPositivePressure(draft.snapshot.targetHotFrontBar)
        targetSetup.targetHotRearBar = sanitizedPositivePressure(draft.snapshot.targetHotRearBar)
        targetSetup.frontSprocketTeeth = draft.snapshot.frontSprocketTeeth
        targetSetup.rearSprocketTeeth = draft.snapshot.rearSprocketTeeth
        targetSetup.engineMap = normalizedNonEmpty(draft.snapshot.engineMap)
        targetSetup.tractionControlLevel = normalizedNonEmpty(draft.snapshot.tractionControlLevel)
        targetSetup.engineBrakeLevel = normalizedNonEmpty(draft.snapshot.engineBrakeLevel)
        targetSetup.antiWheelieLevel = normalizedNonEmpty(draft.snapshot.antiWheelieLevel)
        targetSetup.notes = trimmedNotes
        targetSetup.updatedAt = .now

        if activate {
            vehicle.activeSetupID = targetSetup.id
        }

        do {
            try modelContext.save()
            didSaveTrigger += 1
            onSaved()
            if shouldDismiss {
                dismiss()
            }
        } catch {
            saveErrorMessage = error.localizedDescription
            isShowingSaveError = true
        }
    }

    private func sanitizedPositivePressure(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }

    private func normalizedNonEmpty(_ raw: String?) -> String? {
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

// MARK: - Optional Numeric & Text Input Rows

private struct OptionalIntStepperField: View {
    let title: String
    let unitLabel: String
    let step: Int
    let minimum: Int
    let seedOnPlus: Int
    @Binding var value: Int?
    let language: AppLanguage

    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: OverstintSpacing.sm) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: OverstintSpacing.xs)

            HStack(spacing: 6) {
                Button {
                    let next = value.map { max(minimum, $0 - step) } ?? max(minimum, seedOnPlus - step)
                    value = next
                    text = "\(next)"
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    L10n.format("track.setup.decrease_accessibility", language: language, title)
                )

                TextField(
                    L10n.string("track.setup.unset_placeholder", language: language),
                    text: $text
                )
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .frame(width: 56)
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemFill))
                )
                .focused($isFocused)

                Button {
                    let next = value.map { max(minimum, $0 + step) } ?? seedOnPlus
                    value = next
                    text = "\(next)"
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    L10n.format("track.setup.increase_accessibility", language: language, title)
                )

                Text(unitLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 34, alignment: .leading)

                Button {
                    value = nil
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .opacity(value != nil ? 1 : 0)
                .disabled(value == nil)
                .accessibilityHidden(value == nil)
                .accessibilityLabel(
                    L10n.format("track.setup.clear_accessibility", language: language, title)
                )
            }
        }
        .onAppear {
            text = value.map(String.init) ?? ""
        }
        .onChange(of: text) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                value = nil
            } else if let parsed = Int(trimmed) {
                value = max(minimum, parsed)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                text = value.map(String.init) ?? ""
            }
        }
    }
}

private struct OptionalDoubleStepperField: View {
    let title: String
    let unitLabel: String
    let step: Double
    let minimum: Double
    let seedOnPlus: Double
    let maxFractionDigits: Int
    let unitChangeToken: String
    @Binding var value: Double?
    let language: AppLanguage

    @Environment(\.locale) private var locale
    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: OverstintSpacing.sm) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: OverstintSpacing.xs)

            HStack(spacing: 6) {
                Button {
                    let next = value.map { rounded(max(minimum, $0 - step)) }
                        ?? rounded(max(minimum, seedOnPlus - step))
                    value = next
                    text = formattedNumber(next)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    L10n.format("track.setup.decrease_accessibility", language: language, title)
                )

                TextField(
                    L10n.string("track.setup.unset_placeholder", language: language),
                    text: $text
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .frame(width: 64)
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemFill))
                )
                .focused($isFocused)

                Button {
                    let next = value.map { rounded(max(minimum, $0 + step)) } ?? rounded(seedOnPlus)
                    value = next
                    text = formattedNumber(next)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    L10n.format("track.setup.increase_accessibility", language: language, title)
                )

                Text(unitLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 34, alignment: .leading)

                Button {
                    value = nil
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .opacity(value != nil ? 1 : 0)
                .disabled(value == nil)
                .accessibilityHidden(value == nil)
                .accessibilityLabel(
                    L10n.format("track.setup.clear_accessibility", language: language, title)
                )
            }
        }
        .onAppear {
            text = value.map(formattedNumber) ?? ""
        }
        .onChange(of: unitChangeToken) { _, _ in
            text = value.map(formattedNumber) ?? ""
        }
        .onChange(of: text) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                value = nil
            } else if let parsed = parseDecimal(trimmed) {
                value = max(minimum, parsed)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                text = value.map(formattedNumber) ?? ""
            }
        }
    }

    private func rounded(_ raw: Double) -> Double {
        let factor = pow(10.0, Double(maxFractionDigits))
        let scaled = (raw * factor).rounded() / factor
        return abs(scaled) < 1e-9 ? 0 : scaled
    }

    private func formattedNumber(_ raw: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maxFractionDigits
        return formatter.string(from: NSNumber(value: rounded(raw))) ?? "\(rounded(raw))"
    }

    private func parseDecimal(_ raw: String) -> Double? {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        if let number = formatter.number(from: raw)?.doubleValue, number.isFinite {
            return number
        }
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        if let direct = Double(normalized), direct.isFinite {
            return direct
        }
        return nil
    }
}

private struct OptionalTextRow: View {
    let title: String
    let placeholder: String
    @Binding var value: String?
    let language: AppLanguage

    private var textBinding: Binding<String> {
        Binding(
            get: { value ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                value = trimmed.isEmpty ? nil : newValue
            }
        )
    }

    var body: some View {
        HStack(spacing: OverstintSpacing.sm) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: OverstintSpacing.sm)

            TextField(placeholder, text: textBinding)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.weight(.medium))

            if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    self.value = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(
                    L10n.format("track.setup.clear_accessibility", language: language, title)
                )
            }
        }
    }
}
