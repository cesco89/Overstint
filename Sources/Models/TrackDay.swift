import Foundation
import SwiftData

/// SwiftData model representing a circuit track day and its associated sessions and costs.
@Model
final class TrackDay {
    var id: UUID
    var vehicle: Vehicle?
    var circuitName: String
    var date: Date
    var trackUsageAmount: Double
    var ambientTempC: Double?
    var trackTempC: Double?
    var weatherCondition: TrackWeather
    var appliedSetupID: UUID?
    var registrationCost: Double
    var logisticsCost: Double
    var multiplierApplied: Bool = false
    var notes: String?

    @Relationship(deleteRule: .cascade, inverse: \TrackSession.trackDay)
    var sessions: [TrackSession] = []

    /// Creates a track day record with an idempotent wear-multiplier tracking flag.
    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        circuitName: String,
        date: Date = .now,
        trackUsageAmount: Double = 0.0,
        ambientTempC: Double? = nil,
        trackTempC: Double? = nil,
        weatherCondition: TrackWeather = .sunny,
        appliedSetupID: UUID? = nil,
        registrationCost: Double = 0.0,
        logisticsCost: Double = 0.0,
        multiplierApplied: Bool = false,
        notes: String? = nil
    ) {
        self.id = id
        self.vehicle = vehicle
        self.circuitName = circuitName
        self.date = date
        self.trackUsageAmount = trackUsageAmount
        self.ambientTempC = ambientTempC
        self.trackTempC = trackTempC
        self.weatherCondition = weatherCondition
        self.appliedSetupID = appliedSetupID
        self.registrationCost = registrationCost
        self.logisticsCost = logisticsCost
        self.multiplierApplied = multiplierApplied
        self.notes = notes
    }
}
