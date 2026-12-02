import Foundation
import SwiftData

/// SwiftData model representing a Pre-Track ("Track Ready") or Post-Track ("Back to Road") checklist.
@Model
final class TrackChecklist {
    var id: UUID
    var vehicle: Vehicle?
    var title: String
    var phase: ChecklistPhase

    @Relationship(deleteRule: .cascade, inverse: \ChecklistItem.checklist)
    var items: [ChecklistItem] = []

    /// Creates a track checklist for a specific preparation or return-to-road phase.
    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        title: String,
        phase: ChecklistPhase,
        items: [ChecklistItem] = []
    ) {
        self.id = id
        self.vehicle = vehicle
        self.title = title
        self.phase = phase
        if !items.isEmpty {
            self.items = items
        }
    }
}

/// SwiftData model representing an individual step (with optional Nm torque specification) inside a TrackChecklist.
@Model
final class ChecklistItem {
    var id: UUID
    var checklist: TrackChecklist?
    var title: String
    var torqueSpecNm: String?
    var isChecked: Bool
    var sortOrder: Int

    /// Creates a checklist item with optional Nm torque specification and display sort order.
    init(
        id: UUID = UUID(),
        checklist: TrackChecklist? = nil,
        title: String,
        torqueSpecNm: String? = nil,
        isChecked: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.checklist = checklist
        self.title = title
        self.torqueSpecNm = torqueSpecNm
        self.isChecked = isChecked
        self.sortOrder = sortOrder
    }
}
