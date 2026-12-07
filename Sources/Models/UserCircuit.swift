import Foundation
import SwiftData

/// A circuit created by the user, or the user's edits to a bundled circuit (presetID). Stored apart from the bundle,
/// so it survives app updates. No relationship to vehicles or track days: deleting a circuit never touches history.
@Model
final class UserCircuit {
    var id: UUID
    /// Non-nil = edits to that bundled circuit; nil = circuit created by the user.
    var presetID: String?
    var name: String?
    var locality: String?
    var province: String?
    var regionKey: String?
    /// Added in v1.0.2 (Phase 3.1). User website (http/https); wins over the bundled officialSite; nil = none set.
    var website: String?
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \UserCircuitLayout.circuit)
    var layouts: [UserCircuitLayout] = []

    init(
        id: UUID = UUID(),
        presetID: String? = nil,
        name: String? = nil,
        locality: String? = nil,
        province: String? = nil,
        regionKey: String? = nil,
        website: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.presetID = presetID
        self.name = name
        self.locality = locality
        self.province = province
        self.regionKey = regionKey
        self.website = website
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// A layout of a `UserCircuit`: a bundled layout edited by the user, or a layout added by the user.
@Model
final class UserCircuitLayout {
    var id: UUID
    var circuit: UserCircuit?
    /// Bundled layout id or a UUID string.
    var layoutID: String
    /// nil = bundled label.
    var name: String?
    /// nil = bundled length.
    var lengthMeters: Double?
    var sortOrder: Int = 0

    init(
        id: UUID = UUID(),
        circuit: UserCircuit? = nil,
        layoutID: String,
        name: String? = nil,
        lengthMeters: Double? = nil,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.circuit = circuit
        self.layoutID = layoutID
        self.name = name
        self.lengthMeters = lengthMeters
        self.sortOrder = sortOrder
    }
}
