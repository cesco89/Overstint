import SwiftData
import SwiftUI

/// Detail of one circuit: place, layouts with lengths, edit, restore, delete (user circuits only), website.
struct CircuitDetailView: View {
    let circuitID: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Query(sort: \UserCircuit.createdAt) private var records: [UserCircuit]

    @State private var isShowingEditor: Bool = false
    @State private var isConfirmingRestore: Bool = false
    @State private var isConfirmingDelete: Bool = false
    @State private var isShowingError: Bool = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var circuit: ResolvedCircuit? {
        CircuitDirectory.circuit(id: circuitID, in: CircuitStore.resolvedCircuits(records: records))
    }

    var body: some View {
        Group {
            if let circuit {
                content(for: circuit)
            } else {
                Color.clear
                    .onAppear { dismiss() }
            }
        }
        .alert(
            L10n.string("circuit.editor.save_error", language: activeLanguage),
            isPresented: $isShowingError
        ) {
            Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
        }
    }

    private func content(for circuit: ResolvedCircuit) -> some View {
        List {
            Section {
                LabeledContent(L10n.string("circuit.editor.name_label", language: activeLanguage)) {
                    Text(verbatim: circuit.name)
                }
                if let locality = circuit.locality {
                    LabeledContent(L10n.string("circuit.editor.locality_label", language: activeLanguage)) {
                        Text(verbatim: locality)
                    }
                }
                if let province = circuit.province {
                    LabeledContent(L10n.string("circuit.editor.province_label", language: activeLanguage)) {
                        Text(verbatim: province)
                    }
                }
                LabeledContent(L10n.string("circuit.editor.region_label", language: activeLanguage)) {
                    Text(L10n.string(circuit.regionKey, language: activeLanguage))
                }
            } header: {
                Text(L10n.string("circuit.detail.place_section", language: activeLanguage))
            }

            Section {
                ForEach(circuit.layouts) { layout in
                    VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                        LabeledContent {
                            Text(verbatim: circuitLengthText(layout.lengthMeters, language: activeLanguage))
                                .monospacedDigit()
                        } label: {
                            Text(verbatim: circuitLayoutLabel(layout, language: activeLanguage))
                        }
                        if layout.isEdited, let original = layout.presetLengthMeters {
                            Text(
                                L10n.format(
                                    "circuit.detail.original_length_format",
                                    language: activeLanguage,
                                    circuitLengthText(original, language: activeLanguage)
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(L10n.string("circuit.detail.layouts_section", language: activeLanguage))
            }

            actionsSection(for: circuit)
        }
        .navigationTitle(circuit.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.string("common.edit", language: activeLanguage)) {
                    isShowingEditor = true
                }
            }
        }
        .sheet(isPresented: $isShowingEditor) {
            CircuitEditorSheet(mode: editorMode(for: circuit))
        }
        .confirmationDialog(
            L10n.string("circuit.detail.restore_confirm_title", language: activeLanguage),
            isPresented: $isConfirmingRestore,
            titleVisibility: .visible
        ) {
            Button(L10n.string("circuit.detail.restore_button", language: activeLanguage), role: .destructive) {
                restore(circuit)
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(L10n.string("circuit.detail.restore_confirm_message", language: activeLanguage))
        }
        .confirmationDialog(
            L10n.string("circuit.detail.delete_confirm_title", language: activeLanguage),
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button(L10n.string("circuit.detail.delete_button", language: activeLanguage), role: .destructive) {
                delete(circuit)
            }
            Button(L10n.string("common.cancel", language: activeLanguage), role: .cancel) {}
        } message: {
            Text(L10n.string("circuit.detail.delete_confirm_message", language: activeLanguage))
        }
    }

    @ViewBuilder
    private func actionsSection(for circuit: ResolvedCircuit) -> some View {
        let canRestore = circuit.presetID != nil && circuit.recordID != nil && !circuit.isUserCreated
        if circuit.websiteURL != nil || canRestore || circuit.isUserCreated {
            Section {
                if let url = circuit.websiteURL {
                    Link(destination: url) {
                        Label(
                            L10n.string("circuit.detail.open_website", language: activeLanguage),
                            systemImage: "safari"
                        )
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
                if canRestore {
                    Button {
                        isConfirmingRestore = true
                    } label: {
                        Label(
                            L10n.string("circuit.detail.restore_button", language: activeLanguage),
                            systemImage: "arrow.uturn.backward"
                        )
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
                if circuit.isUserCreated {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(
                            L10n.string("circuit.detail.delete_button", language: activeLanguage),
                            systemImage: "trash"
                        )
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
        }
    }

    private func editorMode(for circuit: ResolvedCircuit) -> CircuitEditorSheet.Mode {
        if circuit.isUserCreated, let recordID = circuit.recordID {
            return .editUser(recordID: recordID)
        }
        return .editPreset(presetID: circuit.presetID ?? circuit.id)
    }

    private func restore(_ circuit: ResolvedCircuit) {
        guard let presetID = circuit.presetID else { return }
        do {
            try CircuitStore.restorePreset(presetID: presetID, in: modelContext)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            isShowingError = true
        }
    }

    private func delete(_ circuit: ResolvedCircuit) {
        guard let recordID = circuit.recordID else { return }
        do {
            try CircuitStore.deleteUserCircuit(recordID: recordID, in: modelContext)
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            isShowingError = true
        }
    }
}
