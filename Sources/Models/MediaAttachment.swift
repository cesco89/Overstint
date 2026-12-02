import Foundation
import SwiftData

/// Reference to a locally persisted image or document stored in `LocalMediaStore`.
@Model final class MediaAttachment {
    var id: UUID
    var relativePath: String
    var caption: String?
    var createdAt: Date

    // Optional inverse back-references to owning entities
    var vehicle: Vehicle?
    var serviceLog: ServiceLog?
    var trackSession: TrackSession?

    init(
        id: UUID = UUID(),
        relativePath: String,
        caption: String? = nil,
        createdAt: Date = .now,
        vehicle: Vehicle? = nil,
        serviceLog: ServiceLog? = nil,
        trackSession: TrackSession? = nil
    ) {
        self.id = id
        self.relativePath = relativePath
        self.caption = caption
        self.createdAt = createdAt
        self.vehicle = vehicle
        self.serviceLog = serviceLog
        self.trackSession = trackSession
    }
}
