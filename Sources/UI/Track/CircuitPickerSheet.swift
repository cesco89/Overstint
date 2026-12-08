import SwiftData
import SwiftUI

/// Length in km with 3 decimals in the display locale (app language + device region), e.g. "4,309 km".
func circuitLengthText(_ meters: Double, language: AppLanguage) -> String {
    let km = (meters / 1000).formatted(
        .number.precision(.fractionLength(3)).locale(L10n.displayLocale(for: language))
    )
    return km + " " + L10n.string("unit.km", language: language)
}

/// Label of a layout: localized preset key, else the user's custom name verbatim.
func circuitLayoutLabel(_ layout: ResolvedLayout, language: AppLanguage) -> String {
    if let key = layout.labelKey {
        return L10n.string(key, language: language)
    }
    return layout.customName ?? ""
}

struct CircuitRegionSection: Identifiable {
    let regionKey: String
    let title: String
    let circuits: [ResolvedCircuit]
    var id: String { regionKey }
}

/// Filters by query and groups by localized region name; `region.other` goes last.
func circuitRegionSections(
    _ circuits: [ResolvedCircuit],
    query: String,
    language: AppLanguage
) -> [CircuitRegionSection] {
    let filtered = circuits.filter { $0.matches(query: query) }
    let grouped = Dictionary(grouping: filtered, by: \.regionKey)
    let sections = grouped.map { key, items in
        CircuitRegionSection(
            regionKey: key,
            title: L10n.string(key, language: language),
            circuits: items
        )
    }
    return sections.sorted { lhs, rhs in
        let lhsOther = lhs.regionKey == CircuitDirectory.otherRegionKey
        let rhsOther = rhs.regionKey == CircuitDirectory.otherRegionKey
        if lhsOther != rhsOther { return rhsOther }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }
}

/// Reusable circuit picker. Returns a `CircuitSelection` through `onSelect`.
struct CircuitPickerSheet: View {
    enum Mode {
        case circuitAndLayout
        case circuitOnly
    }

    let mode: Mode
    let onSelect: @MainActor (CircuitSelection) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Query(sort: \UserCircuit.createdAt) private var records: [UserCircuit]

    @State private var searchText: String = ""
    @State private var layoutCircuit: ResolvedCircuit?
    @State private var isShowingEditor: Bool = false

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var circuits: [ResolvedCircuit] {
        CircuitStore.resolvedCircuits(records: records)
    }

    private var sections: [CircuitRegionSection] {
        circuitRegionSections(circuits, query: searchText, language: activeLanguage)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.circuits) { circuit in
                            Button {
                                choose(circuit)
                            } label: {
                                CircuitRow(circuit: circuit, language: activeLanguage)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text(verbatim: section.title)
                    }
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
            .navigationTitle(L10n.string("circuit.picker.title", language: activeLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                prompt: L10n.string("circuit.picker.search_prompt", language: activeLanguage)
            )
            .navigationDestination(item: $layoutCircuit) { circuit in
                layoutList(for: circuit)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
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
                CircuitEditorSheet(mode: .newCircuit) { saved in
                    choose(saved)
                }
            }
        }
    }

    private func layoutList(for circuit: ResolvedCircuit) -> some View {
        List {
            ForEach(circuit.layouts) { layout in
                Button {
                    finish(circuit: circuit, layoutID: layout.id)
                } label: {
                    HStack {
                        Text(verbatim: circuitLayoutLabel(layout, language: activeLanguage))
                        Spacer()
                        Text(verbatim: circuitLengthText(layout.lengthMeters, language: activeLanguage))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle(L10n.string("circuit.picker.layout_title", language: activeLanguage))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ circuit: ResolvedCircuit) {
        switch mode {
        case .circuitOnly:
            finish(circuit: circuit, layoutID: nil)
        case .circuitAndLayout:
            if circuit.layouts.count > 1 {
                layoutCircuit = circuit
            } else {
                finish(circuit: circuit, layoutID: circuit.layouts.first?.id)
            }
        }
    }

    private func finish(circuit: ResolvedCircuit, layoutID: String?) {
        onSelect(CircuitDirectory.selection(circuit: circuit, layoutID: layoutID))
        dismiss()
    }
}
