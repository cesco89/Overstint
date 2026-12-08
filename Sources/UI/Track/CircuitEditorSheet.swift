import SwiftData
import SwiftUI
import UIKit

/// Two-step wizard to add a circuit or edit one (user-created or bundled).
struct CircuitEditorSheet: View {
    enum Mode {
        case newCircuit
        case editUser(recordID: UUID)
        case editPreset(presetID: String)
    }

    private struct LayoutRow: Identifiable {
        let id: String
        var name: String
        var lengthText: String
        let isPreset: Bool
    }

    let mode: Mode
    let onSaved: (@MainActor (ResolvedCircuit) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Query(sort: \UserCircuit.createdAt) private var records: [UserCircuit]

    @State private var name: String = ""
    @State private var locality: String = ""
    @State private var province: String = ""
    @State private var regionKey: String = CircuitDirectory.otherRegionKey
    @State private var website: String = ""
    @State private var layouts: [LayoutRow] = []

    @State private var didInitialize: Bool = false
    @State private var isShowingStepTwo: Bool = false
    @State private var isSaving: Bool = false
    @State private var isShowingSaveError: Bool = false

    init(mode: Mode, onSaved: (@MainActor (ResolvedCircuit) -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved
    }

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var isPresetMode: Bool {
        if case .editPreset = mode { return true }
        return false
    }

    private var isCreating: Bool {
        if case .newCircuit = mode { return true }
        return false
    }

    private var regionKeys: [String] {
        let keys = [
            "region.it.abruzzo", "region.it.basilicata", "region.it.calabria", "region.it.campania",
            "region.it.emilia_romagna", "region.it.friuli_venezia_giulia", "region.it.lazio",
            "region.it.liguria", "region.it.lombardia", "region.it.marche", "region.it.molise",
            "region.it.piemonte", "region.it.puglia", "region.it.sardegna", "region.it.sicilia",
            "region.it.toscana", "region.it.trentino_alto_adige", "region.it.umbria",
            "region.it.valle_d_aosta", "region.it.veneto"
        ]
        let sorted = keys.sorted {
            L10n.string($0, language: activeLanguage)
                .localizedStandardCompare(L10n.string($1, language: activeLanguage)) == .orderedAscending
        }
        return sorted + [CircuitDirectory.otherRegionKey]
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var websiteIsValid: Bool {
        CircuitDirectory.websiteURL(fromInput: website).isValid
    }

    private var canGoNext: Bool {
        !trimmedName.isEmpty && websiteIsValid
    }

    private var draft: CircuitDraft {
        CircuitDraft(
            name: name,
            locality: locality,
            province: province,
            regionKey: regionKey,
            website: website,
            layouts: layouts.map { row in
                CircuitLayoutDraft(
                    id: row.id,
                    name: row.name,
                    lengthMeters: CircuitDirectory.lengthMeters(fromInput: row.lengthText, language: activeLanguage),
                    isPreset: row.isPreset
                )
            }
        )
    }

    private var canSave: Bool {
        CircuitDirectory.validate(draft).isEmpty && !isSaving
    }

    private var navigationTitleKey: String {
        isCreating ? "circuit.editor.title_new" : "circuit.editor.title_edit"
    }

    var body: some View {
        NavigationStack {
            stepOneForm
                .navigationTitle(L10n.string(navigationTitleKey, language: activeLanguage))
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $isShowingStepTwo) {
                    stepTwoForm
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.string("common.cancel", language: activeLanguage)) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.string("circuit.editor.next", language: activeLanguage)) {
                            isShowingStepTwo = true
                        }
                        .fontWeight(.semibold)
                        .disabled(!canGoNext)
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(L10n.string("common.done", language: activeLanguage)) {
                            dismissKeyboard()
                        }
                    }
                }
                .onAppear(perform: initializeIfNeeded)
        }
    }

    // MARK: - Step 1

    private var stepOneForm: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("circuit.editor.name_label", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(
                        L10n.string("circuit.editor.name_placeholder", language: activeLanguage),
                        text: $name
                    )
                    .textInputAutocapitalization(.words)
                    if trimmedName.isEmpty {
                        Text(L10n.string("circuit.editor.name_required", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if isPresetMode {
                    LabeledContent(L10n.string("circuit.editor.locality_label", language: activeLanguage)) {
                        Text(verbatim: locality)
                    }
                    LabeledContent(L10n.string("circuit.editor.province_label", language: activeLanguage)) {
                        Text(verbatim: province)
                    }
                    LabeledContent(L10n.string("circuit.editor.region_label", language: activeLanguage)) {
                        Text(L10n.string(regionKey, language: activeLanguage))
                    }
                } else {
                    LabeledContent(L10n.string("circuit.editor.locality_label", language: activeLanguage)) {
                        TextField(
                            L10n.string("common.optional", language: activeLanguage),
                            text: $locality
                        )
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                    }
                    LabeledContent(L10n.string("circuit.editor.province_label", language: activeLanguage)) {
                        TextField(
                            L10n.string("common.optional", language: activeLanguage),
                            text: $province
                        )
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                    }
                    Picker(
                        L10n.string("circuit.editor.region_label", language: activeLanguage),
                        selection: $regionKey
                    ) {
                        ForEach(regionKeys, id: \.self) { key in
                            Text(L10n.string(key, language: activeLanguage)).tag(key)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                    Text(L10n.string("circuit.editor.website_label", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(
                        L10n.string("circuit.editor.website_placeholder", language: activeLanguage),
                        text: $website
                    )
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.URL)
                    if !websiteIsValid {
                        Text(L10n.string("circuit.editor.website_invalid", language: activeLanguage))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            } header: {
                Text(L10n.string("circuit.editor.section_identity", language: activeLanguage))
            } footer: {
                Text(stepText(1))
            }
        }
    }

    // MARK: - Step 2

    private var stepTwoForm: some View {
        Form {
            Section {
                if layouts.isEmpty {
                    Text(L10n.string("circuit.editor.layout_required", language: activeLanguage))
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                ForEach($layouts) { $layout in
                    layoutEditor($layout)
                }

                Button {
                    layouts.append(LayoutRow(id: UUID().uuidString, name: "", lengthText: "", isPreset: false))
                } label: {
                    Label(
                        L10n.string("circuit.editor.add_layout", language: activeLanguage),
                        systemImage: "plus.circle"
                    )
                    .frame(minHeight: 44, alignment: .leading)
                }
            } header: {
                Text(L10n.string("circuit.detail.layouts_section", language: activeLanguage))
            } footer: {
                Text(stepText(2))
            }
        }
        .navigationTitle(L10n.string(navigationTitleKey, language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.string("common.save", language: activeLanguage)) {
                    save()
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
        .alert(
            L10n.string("circuit.editor.save_error", language: activeLanguage),
            isPresented: $isShowingSaveError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        }
    }

    private func layoutEditor(_ layout: Binding<LayoutRow>) -> some View {
        let row = layout.wrappedValue
        let lengthIsValid = row.lengthText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || CircuitDirectory.lengthMeters(fromInput: row.lengthText, language: activeLanguage) != nil
        return VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
            if row.isPreset {
                Text(verbatim: row.name)
                    .font(.headline)
                Text(L10n.string("circuit.editor.preset_layout_note", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.string("circuit.editor.layout_name_label", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    L10n.string("circuit.editor.layout_name_placeholder", language: activeLanguage),
                    text: layout.name
                )
                .textInputAutocapitalization(.words)
            }

            LabeledContent(L10n.string("circuit.editor.length_label", language: activeLanguage)) {
                TextField(
                    L10n.string("circuit.editor.length_hint", language: activeLanguage),
                    text: layout.lengthText
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
            }

            if !lengthIsValid {
                Text(L10n.string("circuit.editor.length_invalid", language: activeLanguage))
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if !row.isPreset {
                Button(role: .destructive) {
                    layouts.removeAll { $0.id == row.id }
                } label: {
                    Label(
                        L10n.string("circuit.editor.remove_layout", language: activeLanguage),
                        systemImage: "trash"
                    )
                    .frame(minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func stepText(_ step: Int) -> String {
        L10n.format("circuit.editor.step_format", language: activeLanguage, Int64(step), Int64(2))
    }

    // MARK: - Initialization

    private func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        let resolved = CircuitStore.resolvedCircuits(records: records)
        let existing: ResolvedCircuit?
        switch mode {
        case .newCircuit:
            existing = nil
        case .editUser(let recordID):
            existing = CircuitDirectory.circuit(id: CircuitDirectory.userIDPrefix + recordID.uuidString, in: resolved)
        case .editPreset(let presetID):
            existing = CircuitDirectory.circuit(id: presetID, in: resolved)
        }

        guard let existing else {
            layouts = [LayoutRow(id: UUID().uuidString, name: "", lengthText: "", isPreset: false)]
            return
        }

        let prefill = CircuitStore.draft(for: existing, language: activeLanguage)
        name = prefill.name
        locality = prefill.locality
        province = prefill.province
        regionKey = prefill.regionKey ?? CircuitDirectory.otherRegionKey
        website = prefill.website
        layouts = prefill.layouts.map { item in
            LayoutRow(
                id: item.id,
                name: item.name,
                lengthText: item.lengthMeters.map {
                    NumberFieldText.format($0 / 1000, language: activeLanguage, maxFractionDigits: 3)
                } ?? "",
                isPreset: item.isPreset
            )
        }
    }

    // MARK: - Persistence

    private func save() {
        guard canSave else { return }
        isSaving = true
        let currentDraft = draft

        do {
            let savedID: String
            switch mode {
            case .newCircuit:
                let record = try CircuitStore.createUserCircuit(currentDraft, in: modelContext)
                savedID = CircuitDirectory.userIDPrefix + record.id.uuidString
            case .editUser(let recordID):
                try CircuitStore.updateUserCircuit(recordID: recordID, draft: currentDraft, in: modelContext)
                savedID = CircuitDirectory.userIDPrefix + recordID.uuidString
            case .editPreset(let presetID):
                try CircuitStore.saveEdits(presetID: presetID, draft: currentDraft, in: modelContext)
                savedID = presetID
            }
            try modelContext.save()

            // The save succeeded: a fetch problem now must not show the save error (3.1 AUDIT L3).
            let records = (try? CircuitStore.fetchRecords(in: modelContext)) ?? []
            let resolved = CircuitStore.resolvedCircuits(records: records)
            if let circuit = CircuitDirectory.circuit(id: savedID, in: resolved) {
                onSaved?(circuit)
            }
            dismiss()
        } catch {
            modelContext.rollback()
            isSaving = false
            isShowingSaveError = true
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
