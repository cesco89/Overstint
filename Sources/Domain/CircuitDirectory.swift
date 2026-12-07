import Foundation

/// Plain copy of a stored user circuit record (SwiftData model `UserCircuit`, Plan 3.1.3).
/// presetID != nil: edits to a bundled circuit; nil: circuit created by the user.
struct CircuitOverrideSnapshot: Sendable, Hashable {
    var recordID: UUID
    var presetID: String?
    var name: String?
    var locality: String?
    var province: String?
    var regionKey: String?
    var website: String?   // website nil = bundled officialSite (or none)
    var layouts: [CircuitLayoutOverrideSnapshot]
}

/// layoutID = preset layout id, or a UUID string for a layout added by the user.
/// name nil = preset label; lengthMeters nil = preset length.
struct CircuitLayoutOverrideSnapshot: Sendable, Hashable {
    var layoutID: String
    var name: String?
    var lengthMeters: Double?
    var sortOrder: Int
}

struct ResolvedLayout: Sendable, Hashable, Identifiable {
    let id: String
    let labelKey: String?
    let customName: String?
    let lengthMeters: Double
    let presetLengthMeters: Double?   // nil for user layouts
    var isEdited: Bool { presetLengthMeters != nil && presetLengthMeters != lengthMeters }
}

struct ResolvedCircuit: Sendable, Hashable, Identifiable {
    let id: String              // preset id, or "user-<UUID>"
    let presetID: String?
    let recordID: UUID?
    let name: String
    let shortName: String?
    let locality: String?
    let province: String?
    let regionKey: String       // "region.other" when unknown
    let layouts: [ResolvedLayout]
    let websiteURL: URL?        // user website if set, else bundled officialSite; nil = no "Open official website" button
    let bundledWebsiteURL: URL? // bundled officialSite (nil for user circuits)
    let isUserCreated: Bool
    let isEdited: Bool          // preset with any override value (website included)

    /// Written to `TrackDay.circuitName`.
    var displayName: String { shortName ?? name }

    /// Trimmed; empty = true; case- and diacritic-insensitive contains on name, shortName, locality, province.
    func matches(query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if needle.isEmpty { return true }
        let fields: [String?] = [name, shortName, locality, province]
        return fields.contains { field in
            guard let field else { return false }
            return field.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

/// What a picker returns.
struct CircuitSelection: Sendable, Hashable {
    let circuitID: String
    let layoutID: String?
    let displayName: String
    let lengthMeters: Double?
}

struct CircuitLayoutDraft: Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var lengthMeters: Double?
    var isPreset: Bool
}

struct CircuitDraft: Sendable, Hashable {
    var name: String
    var locality: String
    var province: String
    var regionKey: String?
    var website: String
    var layouts: [CircuitLayoutDraft]
}

enum CircuitDraftIssue: Sendable, Hashable {
    case missingName
    case missingLayout
    case missingLayoutName(String)
    case invalidLength(String)
    case invalidWebsite
}

enum CircuitDirectory: Sendable {
    static let userIDPrefix = "user-"
    static let otherRegionKey = "region.other"
    static let validLengthMeters: ClosedRange<Double> = 100...30_000

    /// Merges the bundled catalog with the user's records.
    ///
    /// Merge rules:
    /// 1. Each catalog circuit gives one `ResolvedCircuit`, preset layouts in catalog order. If an override with the same
    ///    `presetID` exists: `name` replaces `name` and `shortName` (shortName becomes nil); each preset layout takes
    ///    `lengthMeters`/`name` from the override layout with the same `layoutID` when non-nil (the user value wins even if
    ///    the catalog value changed in a newer bundle); override layouts whose `layoutID` is not a preset layout are appended
    ///    (sorted by `sortOrder`) when they have a name and a valid length, otherwise ignored. Website: `websiteURL` is the
    ///    override `website` when it is a valid http/https URL (the user value wins over the bundle, also after a bundle
    ///    update), else the catalog `officialSiteURL`, else nil; `bundledWebsiteURL` is the catalog `officialSiteURL`.
    ///    `isEdited` is true for any applied override value (name, website, layout values) or appended layout. When several
    ///    records share a presetID, the first by recordID string order is used.
    /// 2. An override whose `presetID` is not in the catalog (removed in a later bundle) is shown as a user circuit if it has
    ///    a non-empty name and at least one valid layout; otherwise it is ignored (the record stays in the store).
    /// 3. A user circuit (`presetID == nil`) has id `"user-<UUID>"`, `isUserCreated` true, regionKey `regionKey ?? otherRegionKey`,
    ///    `websiteURL` from its `website` when valid (else nil), `bundledWebsiteURL` nil; layouts with valid length only.
    ///    `sourceURLs` are never copied into `ResolvedCircuit` (they are not a link).
    /// 4. The result is sorted by `displayName` (localized standard compare); grouping by region is done by the UI.
    static func resolve(catalog: CircuitCatalog, overrides: [CircuitOverrideSnapshot]) -> [ResolvedCircuit] {
        let sortedOverrides = overrides.sorted { $0.recordID.uuidString < $1.recordID.uuidString }
        var presetOverrides: [String: CircuitOverrideSnapshot] = [:]
        var result: [ResolvedCircuit] = []

        for record in sortedOverrides {
            guard let presetID = record.presetID, catalog.circuit(id: presetID) != nil else { continue }
            if presetOverrides[presetID] == nil { presetOverrides[presetID] = record }
        }

        for circuit in catalog.circuits {
            result.append(resolvePreset(circuit, override: presetOverrides[circuit.id]))
        }

        for record in sortedOverrides {
            if let presetID = record.presetID {
                guard catalog.circuit(id: presetID) == nil else { continue }
                guard let resolved = resolveUser(record, requireLayout: true) else { continue }
                result.append(resolved)
            } else if let resolved = resolveUser(record, requireLayout: false) {
                result.append(resolved)
            }
        }

        return result.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    static func circuit(id: String, in circuits: [ResolvedCircuit]) -> ResolvedCircuit? {
        circuits.first { $0.id == id }
    }

    /// True when a circuit has this name or display name (trimmed, case and diacritics ignored). Empty name: false.
    static func containsCircuit(named name: String, in circuits: [ResolvedCircuit]) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return circuits.contains { circuit in
            circuit.name.compare(trimmed, options: options) == .orderedSame
                || circuit.displayName.compare(trimmed, options: options) == .orderedSame
        }
    }

    /// Initial state of the track day form switch "Add to Circuits" (G2): ON for a new day (D4), OFF when a saved day is edited,
    /// so a day saved with the switch OFF (or typed before the switch existed) never becomes a circuit without a new tap (V12-L5).
    static func addsTypedCircuitByDefault(isEditingExistingDay: Bool) -> Bool {
        !isEditingExistingDay
    }

    static func selection(circuit: ResolvedCircuit, layoutID: String?) -> CircuitSelection {
        let layout = layoutID.flatMap { id in circuit.layouts.first { $0.id == id } }
        return CircuitSelection(
            circuitID: circuit.id,
            layoutID: layout?.id,
            displayName: circuit.displayName,
            lengthMeters: layout?.lengthMeters
        )
    }

    /// Length typed by the user: values >= 100 are metres, smaller values are km. nil when empty, invalid or outside validLengthMeters.
    static func lengthMeters(fromInput text: String, language: AppLanguage) -> Double? {
        guard let value = NumberFieldText.parse(text, language: language), value.isFinite else { return nil }
        let meters = value >= 100 ? value : (value * 1000).rounded()
        return validLengthMeters.contains(meters) ? meters : nil
    }

    /// Website typed by the user: trimmed; valid only with scheme http or https, a non-empty host containing a dot and no spaces.
    /// Returns (url, isValid): "" -> (nil, true) (not entered); invalid -> (nil, false). No scheme is added automatically.
    static func websiteURL(fromInput text: String) -> (url: URL?, isValid: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return (nil, true) }
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty, host.contains(".") else {
            return (nil, false)
        }
        return (url, true)
    }

    static func validate(_ draft: CircuitDraft) -> [CircuitDraftIssue] {
        var issues: [CircuitDraftIssue] = []
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.missingName)
        }
        if draft.layouts.isEmpty {
            issues.append(.missingLayout)
        }
        for layout in draft.layouts {
            if !layout.isPreset, layout.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.missingLayoutName(layout.id))
            }
            if let length = layout.lengthMeters, length.isFinite, validLengthMeters.contains(length) {
                continue
            }
            issues.append(.invalidLength(layout.id))
        }
        if !websiteURL(fromInput: draft.website).isValid {
            issues.append(.invalidWebsite)
        }
        return issues
    }

    // MARK: - Private helpers

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func validWebsite(_ text: String?) -> URL? {
        guard let text else { return nil }
        let parsed = websiteURL(fromInput: text)
        return parsed.isValid ? parsed.url : nil
    }

    private static func validLength(_ value: Double?) -> Double? {
        guard let value, value.isFinite, validLengthMeters.contains(value) else { return nil }
        return value
    }

    private static func resolvePreset(_ circuit: CatalogCircuit, override: CircuitOverrideSnapshot?) -> ResolvedCircuit {
        let bundledURL = circuit.officialSiteURL
        guard let override else {
            return ResolvedCircuit(
                id: circuit.id, presetID: circuit.id, recordID: nil,
                name: circuit.name, shortName: circuit.shortName,
                locality: circuit.locality, province: circuit.province, regionKey: circuit.regionKey,
                layouts: circuit.layouts.map {
                    ResolvedLayout(id: $0.id, labelKey: $0.labelKey, customName: nil,
                                   lengthMeters: Double($0.lengthMeters), presetLengthMeters: Double($0.lengthMeters))
                },
                websiteURL: bundledURL, bundledWebsiteURL: bundledURL,
                isUserCreated: false, isEdited: false
            )
        }

        var edited = false
        let overrideName = nonEmpty(override.name)
        if overrideName != nil { edited = true }
        let locality = nonEmpty(override.locality)
        let province = nonEmpty(override.province)
        let regionKey = nonEmpty(override.regionKey)
        if locality != nil || province != nil || regionKey != nil { edited = true }

        var layouts: [ResolvedLayout] = circuit.layouts.map { preset in
            let presetLength = Double(preset.lengthMeters)
            let match = override.layouts.first { $0.layoutID == preset.id }
            let length = validLength(match?.lengthMeters)
            let name = nonEmpty(match?.name)
            if length != nil || name != nil { edited = true }
            return ResolvedLayout(id: preset.id, labelKey: preset.labelKey, customName: name,
                                  lengthMeters: length ?? presetLength, presetLengthMeters: presetLength)
        }

        let presetLayoutIDs = Set(circuit.layouts.map(\.id))
        let added = override.layouts
            .filter { !presetLayoutIDs.contains($0.layoutID) }
            .sorted { $0.sortOrder < $1.sortOrder }
        for layout in added {
            guard let name = nonEmpty(layout.name), let length = validLength(layout.lengthMeters) else { continue }
            layouts.append(ResolvedLayout(id: layout.layoutID, labelKey: nil, customName: name,
                                          lengthMeters: length, presetLengthMeters: nil))
            edited = true
        }

        let userURL = validWebsite(override.website)
        if userURL != nil { edited = true }

        return ResolvedCircuit(
            id: circuit.id, presetID: circuit.id, recordID: override.recordID,
            name: overrideName ?? circuit.name,
            shortName: overrideName == nil ? circuit.shortName : nil,
            locality: locality ?? circuit.locality,
            province: province ?? circuit.province,
            regionKey: regionKey ?? circuit.regionKey,
            layouts: layouts,
            websiteURL: userURL ?? bundledURL, bundledWebsiteURL: bundledURL,
            isUserCreated: false, isEdited: edited
        )
    }

    private static func resolveUser(_ record: CircuitOverrideSnapshot, requireLayout: Bool) -> ResolvedCircuit? {
        guard let name = nonEmpty(record.name) else { return nil }
        let layouts: [ResolvedLayout] = record.layouts
            .sorted { $0.sortOrder < $1.sortOrder }
            .compactMap { layout in
                guard let length = validLength(layout.lengthMeters) else { return nil }
                return ResolvedLayout(id: layout.layoutID, labelKey: nil, customName: nonEmpty(layout.name),
                                      lengthMeters: length, presetLengthMeters: nil)
            }
        if requireLayout && layouts.isEmpty { return nil }
        return ResolvedCircuit(
            id: userIDPrefix + record.recordID.uuidString, presetID: nil, recordID: record.recordID,
            name: name, shortName: nil,
            locality: nonEmpty(record.locality), province: nonEmpty(record.province),
            regionKey: nonEmpty(record.regionKey) ?? otherRegionKey,
            layouts: layouts,
            websiteURL: validWebsite(record.website), bundledWebsiteURL: nil,
            isUserCreated: true, isEdited: false
        )
    }
}
