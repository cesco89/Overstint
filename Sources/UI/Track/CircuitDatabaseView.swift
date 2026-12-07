import SwiftData
import SwiftUI

/// Row shared by the picker and the circuits database.
struct CircuitRow: View {
    let circuit: ResolvedCircuit
    let language: AppLanguage

    private var placeLine: String {
        var parts: [String] = []
        if circuit.name != circuit.displayName {
            parts.append(circuit.name)
        }
        let locality = circuit.locality ?? ""
        let province = circuit.province ?? ""
        if !locality.isEmpty {
            parts.append(province.isEmpty ? locality : "\(locality) (\(province))")
        } else if !province.isEmpty {
            parts.append(province)
        }
        return parts.joined(separator: " - ")
    }

    private var lengthsLine: String {
        circuit.layouts
            .map { circuitLengthText($0.lengthMeters, language: language) }
            .joined(separator: " / ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: OverstintSpacing.sm) {
            VStack(alignment: .leading, spacing: OverstintSpacing.xs) {
                Text(verbatim: circuit.displayName)
                    .font(.headline)
                if !placeLine.isEmpty {
                    Text(verbatim: placeLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if circuit.isUserCreated || circuit.isEdited {
                    HStack(spacing: OverstintSpacing.xs) {
                        if circuit.isUserCreated {
                            OverstintPillBadge(
                                titleKey: "circuit.database.custom_badge",
                                systemImage: "person.fill",
                                tint: .teal
                            )
                        }
                        if circuit.isEdited {
                            OverstintPillBadge(
                                titleKey: "circuit.database.edited_badge",
                                systemImage: "pencil",
                                tint: .orange
                            )
                        }
                    }
                }
            }
            Spacer(minLength: OverstintSpacing.sm)
            if !lengthsLine.isEmpty {
                Text(verbatim: lengthsLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Browse, add and edit circuits (bundled ones are editable, never hidden).
struct CircuitDatabaseView: View {
    @Environment(\.locale) private var locale
    @Query(sort: \UserCircuit.createdAt) private var records: [UserCircuit]

    @State private var searchText: String = ""
    @State private var isShowingEditor: Bool = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var sections: [CircuitRegionSection] {
        circuitRegionSections(
            CircuitStore.resolvedCircuits(records: records),
            query: searchText,
            language: activeLanguage
        )
    }

    var body: some View {
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.circuits) { circuit in
                        NavigationLink {
                            CircuitDetailView(circuitID: circuit.id)
                        } label: {
                            CircuitRow(circuit: circuit, language: activeLanguage)
                        }
                    }
                } header: {
                    Text(verbatim: section.title)
                }
            }

            Section {
            } footer: {
                Text(L10n.string("circuit.database.footer_note", language: activeLanguage))
            }
        }
        .overlay {
            if sections.isEmpty {
                ContentUnavailableView(
                    L10n.string("circuit.picker.no_results", language: activeLanguage),
                    systemImage: "magnifyingglass"
                )
            }
        }
        .navigationTitle(L10n.string("circuit.database.title", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            prompt: L10n.string("circuit.picker.search_prompt", language: activeLanguage)
        )
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isShowingEditor = true
                } label: {
                    Label(
                        L10n.string("circuit.picker.add_button", language: activeLanguage),
                        systemImage: "plus"
                    )
                }
            }
        }
        .sheet(isPresented: $isShowingEditor) {
            CircuitEditorSheet(mode: .newCircuit)
        }
    }
}
