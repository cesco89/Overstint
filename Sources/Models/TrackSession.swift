import Foundation
import SwiftData

/// SwiftData model representing an individual on-track session within a TrackDay.
@Model
final class TrackSession {
    var id: UUID
    var trackDay: TrackDay?
    var sessionNumber: Int
    var recordedAt: Date
    var frontPressureHotBar: Double?
    var rearPressureHotBar: Double?
    var frontPressureReturnBar: Double?
    var rearPressureReturnBar: Double?
    var manualBestLapSeconds: Double?
    var countedAsHeatCycle: Bool
    var riderFeedback: String?
    var setupDeltaNotes: String?
    /// Added in v1.0.2 (Phase 3.1). Laps done in the session; nil = not recorded.
    var lapCount: Int?
    /// Added in v1.0.2 (Phase 3.1). Minutes on track (pit exit to pit entry), typed by the user; drives wear of hour-counted vehicles.
    var durationMinutes: Int?

    @Relationship(deleteRule: .cascade, inverse: \MediaAttachment.trackSession)
    var attachments: [MediaAttachment] = []

    /// Creates a track session log with canonical bar tire pressures and optional heat-cycle tracking.
    init(
        id: UUID = UUID(),
        trackDay: TrackDay? = nil,
        sessionNumber: Int = 1,
        recordedAt: Date = .now,
        frontPressureHotBar: Double? = nil,
        rearPressureHotBar: Double? = nil,
        frontPressureReturnBar: Double? = nil,
        rearPressureReturnBar: Double? = nil,
        manualBestLapSeconds: Double? = nil,
        countedAsHeatCycle: Bool = false,
        riderFeedback: String? = nil,
        setupDeltaNotes: String? = nil,
        lapCount: Int? = nil,
        durationMinutes: Int? = nil
    ) {
        self.id = id
        self.trackDay = trackDay
        self.sessionNumber = sessionNumber
        self.recordedAt = recordedAt
        self.frontPressureHotBar = frontPressureHotBar
        self.rearPressureHotBar = rearPressureHotBar
        self.frontPressureReturnBar = frontPressureReturnBar
        self.rearPressureReturnBar = rearPressureReturnBar
        self.manualBestLapSeconds = manualBestLapSeconds
        self.countedAsHeatCycle = countedAsHeatCycle
        self.riderFeedback = riderFeedback
        self.setupDeltaNotes = setupDeltaNotes
        self.lapCount = lapCount
        self.durationMinutes = durationMinutes
    }
}
