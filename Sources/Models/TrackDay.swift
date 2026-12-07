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
    /// Added in v1.0.2 (Phase 3.1). Id from `CircuitDirectory` (bundled id like "mugello" or "user-<UUID>"); nil = free-text circuit.
    /// `circuitName` keeps the shown name.
    var circuitID: String?
    /// Added in v1.0.2 (Phase 3.1). Layout id within the circuit; nil = none chosen.
    var circuitLayoutID: String?
    /// Added in v1.0.2 (Phase 3.1). Lap length copied when the day is entered, so later edits to the circuit database do not change history.
    var circuitLengthMeters: Double?
    /// Added in v1.0.2 (Phase 3.1). True = `trackUsageAmount` typed by the user; false = computed from sessions when possible.
    var usageManualOverride: Bool = false
    /// Added in v1.0.2 (Phase 3.1, G1). Odometer log written by Apply; nil = not applied, nothing added, or applied before v1.0.2 (no undo data).
    var appliedOdometerLogID: UUID?
    /// Added in v1.0.2 (Phase 3.1, G1). Components not paused when the wear was applied; aligned with the two arrays below.
    var appliedComponentIDs: [UUID] = []
    /// Aligned with `appliedComponentIDs`: track bonus added by Apply (vehicle unit; 0 when none).
    var appliedComponentBonuses: [Double] = []
    /// Aligned with `appliedComponentIDs`: `lastResetDate` at Apply. Compared at delete with the current date and the day's date (TrackEngine.appliedUsageUndo).
    var appliedComponentResetDates: [Date] = []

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
        notes: String? = nil,
        circuitID: String? = nil,
        circuitLayoutID: String? = nil,
        circuitLengthMeters: Double? = nil,
        usageManualOverride: Bool = false,
        appliedOdometerLogID: UUID? = nil,
        appliedComponentIDs: [UUID] = [],
        appliedComponentBonuses: [Double] = [],
        appliedComponentResetDates: [Date] = []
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
        self.circuitID = circuitID
        self.circuitLayoutID = circuitLayoutID
        self.circuitLengthMeters = circuitLengthMeters
        self.usageManualOverride = usageManualOverride
        self.appliedOdometerLogID = appliedOdometerLogID
        self.appliedComponentIDs = appliedComponentIDs
        self.appliedComponentBonuses = appliedComponentBonuses
        self.appliedComponentResetDates = appliedComponentResetDates
    }
}
