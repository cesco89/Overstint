import Foundation
import SwiftData

enum CircuitStoreError: Error, Sendable, Equatable {
    case invalidDraft([CircuitDraftIssue])
    case notFound
}

/// SwiftData bridge for user circuits and edits to bundled circuits. Store functions never call `save()`: callers save the context.
@MainActor
enum CircuitStore {
    private static let lengthTolerance: Double = 0.5

    /// Plain copy of the record, `website` included.
    static func snapshot(of record: UserCircuit) -> CircuitOverrideSnapshot {
        CircuitOverrideSnapshot(
            recordID: record.id,
            presetID: record.presetID,
            name: record.name,
            locality: record.locality,
            province: record.province,
            regionKey: record.regionKey,
            website: record.website,
            layouts: record.layouts.map {
                CircuitLayoutOverrideSnapshot(
                    layoutID: $0.layoutID,
                    name: $0.name,
                    lengthMeters: $0.lengthMeters,
                    sortOrder: $0.sortOrder
                )
            }
        )
    }

    static func fetchRecords(in context: ModelContext) throws -> [UserCircuit] {
        try context.fetch(FetchDescriptor<UserCircuit>())
    }

    /// Bundled circuits merged with the user's records.
    static func resolvedCircuits(catalog: CircuitCatalog = .bundled, records: [UserCircuit]) -> [ResolvedCircuit] {
        CircuitDirectory.resolve(catalog: catalog, overrides: records.map { snapshot(of: $0) })
    }

    /// Draft prefilled from a resolved circuit. Preset layout names are localized for display only.
    static func draft(for circuit: ResolvedCircuit, language: AppLanguage) -> CircuitDraft {
        CircuitDraft(
            name: circuit.name,
            locality: circuit.locality ?? "",
            province: circuit.province ?? "",
            regionKey: circuit.regionKey,
            website: circuit.websiteURL?.absoluteString ?? "",
            layouts: circuit.layouts.map { layout in
                let isPreset = layout.presetLengthMeters != nil
                let displayName: String
                if let custom = layout.customName {
                    displayName = custom
                } else if let key = layout.labelKey {
                    displayName = L10n.string(key, language: language)
                } else {
                    displayName = ""
                }
                return CircuitLayoutDraft(id: layout.id, name: displayName, lengthMeters: layout.lengthMeters, isPreset: isPreset)
            }
        )
    }

    /// Stores only what differs from the bundle; if nothing differs, deletes the record.
    static func saveEdits(
        presetID: String,
        draft: CircuitDraft,
        catalog: CircuitCatalog = .bundled,
        in context: ModelContext
    ) throws {
        try validate(draft)
        guard let bundled = catalog.circuit(id: presetID) else { throw CircuitStoreError.notFound }

        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name: String? = trimmedName == bundled.name ? nil : trimmedName

        let trimmedSite = draft.website.trimmingCharacters(in: .whitespacesAndNewlines)
        var website: String?
        if !trimmedSite.isEmpty {
            let sameAsBundled = trimmedSite == bundled.officialSite
                || (bundled.officialSiteURL.map { $0.absoluteString == trimmedSite } ?? false)
            if !sameAsBundled { website = trimmedSite }
        }

        var layoutValues: [(layoutID: String, name: String?, length: Double)] = []
        for item in draft.layouts {
            guard let length = item.lengthMeters else { continue }
            if item.isPreset {
                guard let preset = bundled.layouts.first(where: { $0.id == item.id }) else { continue }
                if abs(length - Double(preset.lengthMeters)) > lengthTolerance {
                    layoutValues.append((item.id, nil, length))
                }
            } else {
                layoutValues.append((item.id, item.name.trimmingCharacters(in: .whitespacesAndNewlines), length))
            }
        }

        let existing = try fetchRecords(in: context).filter { $0.presetID == presetID }
        if name == nil && website == nil && layoutValues.isEmpty {
            for record in existing { delete(record, in: context) }
            return
        }

        let record: UserCircuit
        if let first = existing.first {
            record = first
        } else {
            record = UserCircuit(presetID: presetID)
            context.insert(record)
        }
        record.name = name
        record.website = website
        record.updatedAt = .now
        let stored: [(String, String?, Double, Int)] = layoutValues.enumerated().map { index, value in
            (value.layoutID, value.name, value.length, index)
        }
        replaceLayouts(of: record, with: stored, in: context)
    }

    static func restorePreset(presetID: String, in context: ModelContext) throws {
        for record in try fetchRecords(in: context) where record.presetID == presetID {
            delete(record, in: context)
        }
    }

    @discardableResult
    static func createUserCircuit(_ draft: CircuitDraft, in context: ModelContext) throws -> UserCircuit {
        try validate(draft)
        let record = UserCircuit()
        context.insert(record)
        apply(draft, to: record, in: context)
        return record
    }

    /// User circuit from a circuit typed in the track day form: region Other, one layout. Caller saves the context.
    static func createFromTypedCircuit(
        name: String,
        lengthMeters: Double,
        layoutName: String,
        in context: ModelContext
    ) throws -> CircuitSelection {
        let layoutID = UUID().uuidString
        let draft = CircuitDraft(
            name: name,
            locality: "",
            province: "",
            regionKey: CircuitDirectory.otherRegionKey,
            website: "",
            layouts: [CircuitLayoutDraft(id: layoutID, name: layoutName, lengthMeters: lengthMeters, isPreset: false)]
        )
        let record = try createUserCircuit(draft, in: context)
        return CircuitSelection(
            circuitID: CircuitDirectory.userIDPrefix + record.id.uuidString,
            layoutID: layoutID,
            displayName: record.name ?? name,
            lengthMeters: lengthMeters
        )
    }

    static func updateUserCircuit(
        recordID: UUID,
        draft: CircuitDraft,
        catalog: CircuitCatalog = .bundled,
        in context: ModelContext
    ) throws {
        try validate(draft)
        guard let record = try userRecord(recordID, catalog: catalog, in: context) else {
            throw CircuitStoreError.notFound
        }
        // An edit whose bundled circuit left the catalog is shown as a user circuit: it becomes one (3.1 AUDIT M3).
        record.presetID = nil
        apply(draft, to: record, in: context)
    }

    static func deleteUserCircuit(recordID: UUID, catalog: CircuitCatalog = .bundled, in context: ModelContext) throws {
        guard let record = try userRecord(recordID, catalog: catalog, in: context) else {
            throw CircuitStoreError.notFound
        }
        delete(record, in: context)
    }

    // MARK: - Private helpers

    /// A user circuit, or an edit record whose presetID is no longer in `catalog` (shown as a user circuit).
    private static func userRecord(_ recordID: UUID, catalog: CircuitCatalog, in context: ModelContext) throws -> UserCircuit? {
        try fetchRecords(in: context).first { record in
            guard record.id == recordID else { return false }
            guard let presetID = record.presetID else { return true }
            return catalog.circuit(id: presetID) == nil
        }
    }

    private static func validate(_ draft: CircuitDraft) throws {
        let issues = CircuitDirectory.validate(draft)
        if !issues.isEmpty { throw CircuitStoreError.invalidDraft(issues) }
    }

    private static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func apply(_ draft: CircuitDraft, to record: UserCircuit, in context: ModelContext) {
        record.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        record.locality = nonEmpty(draft.locality)
        record.province = nonEmpty(draft.province)
        record.regionKey = draft.regionKey
        record.website = nonEmpty(draft.website)
        record.updatedAt = .now
        let values: [(String, String?, Double, Int)] = draft.layouts.enumerated().compactMap { index, layout in
            guard let length = layout.lengthMeters else { return nil }
            return (layout.id, layout.name.trimmingCharacters(in: .whitespacesAndNewlines), length, index)
        }
        replaceLayouts(of: record, with: values, in: context)
    }

    private static func replaceLayouts(
        of record: UserCircuit,
        with values: [(String, String?, Double, Int)],
        in context: ModelContext
    ) {
        let old = record.layouts
        record.layouts = []
        for layout in old { context.delete(layout) }
        for value in values {
            let layout = UserCircuitLayout(
                circuit: record,
                layoutID: value.0,
                name: value.1,
                lengthMeters: value.2,
                sortOrder: value.3
            )
            context.insert(layout)
            if !record.layouts.contains(where: { $0.id == layout.id }) {
                record.layouts.append(layout)
            }
        }
    }

    private static func delete(_ record: UserCircuit, in context: ModelContext) {
        let old = record.layouts
        record.layouts = []
        for layout in old { context.delete(layout) }
        context.delete(record)
    }
}
