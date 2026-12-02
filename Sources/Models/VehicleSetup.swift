import Foundation
import SwiftData

/// SwiftData model representing a Road Baseline or circuit-specific vehicle setup.
/// All target tire pressures are stored canonically in bar for lossless conversion.
@Model
final class VehicleSetup {
    var id: UUID
    var vehicle: Vehicle?
    var name: String
    var circuitName: String?
    var isRoadBaseline: Bool

    // Suspension settings (clicks from fully closed / preload turns / fork height in mm)
    var forkCompressionClicks: Int?
    var forkReboundClicks: Int?
    var forkPreloadTurns: Double?
    var forkHeightMm: Double?
    var shockCompressionClicks: Int?
    var shockReboundClicks: Int?
    var shockPreloadTurns: Double?

    // Canonical target tire pressures (bar)
    var targetColdFrontBar: Double?
    var targetColdRearBar: Double?
    var targetHotFrontBar: Double?
    var targetHotRearBar: Double?

    // Gearing and rider electronics
    var frontSprocketTeeth: Int?
    var rearSprocketTeeth: Int?
    var engineMap: String?
    var tractionControlLevel: String?
    var engineBrakeLevel: String?
    var antiWheelieLevel: String?

    var notes: String?
    var updatedAt: Date

    /// Creates a vehicle setup profile with optional suspension, canonical bar pressure, gearing, and electronics values.
    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        name: String,
        circuitName: String? = nil,
        isRoadBaseline: Bool = false,
        forkCompressionClicks: Int? = nil,
        forkReboundClicks: Int? = nil,
        forkPreloadTurns: Double? = nil,
        forkHeightMm: Double? = nil,
        shockCompressionClicks: Int? = nil,
        shockReboundClicks: Int? = nil,
        shockPreloadTurns: Double? = nil,
        targetColdFrontBar: Double? = nil,
        targetColdRearBar: Double? = nil,
        targetHotFrontBar: Double? = nil,
        targetHotRearBar: Double? = nil,
        frontSprocketTeeth: Int? = nil,
        rearSprocketTeeth: Int? = nil,
        engineMap: String? = nil,
        tractionControlLevel: String? = nil,
        engineBrakeLevel: String? = nil,
        antiWheelieLevel: String? = nil,
        notes: String? = nil,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.vehicle = vehicle
        self.name = name
        self.circuitName = circuitName
        self.isRoadBaseline = isRoadBaseline
        self.forkCompressionClicks = forkCompressionClicks
        self.forkReboundClicks = forkReboundClicks
        self.forkPreloadTurns = forkPreloadTurns
        self.forkHeightMm = forkHeightMm
        self.shockCompressionClicks = shockCompressionClicks
        self.shockReboundClicks = shockReboundClicks
        self.shockPreloadTurns = shockPreloadTurns
        self.targetColdFrontBar = targetColdFrontBar
        self.targetColdRearBar = targetColdRearBar
        self.targetHotFrontBar = targetHotFrontBar
        self.targetHotRearBar = targetHotRearBar
        self.frontSprocketTeeth = frontSprocketTeeth
        self.rearSprocketTeeth = rearSprocketTeeth
        self.engineMap = engineMap
        self.tractionControlLevel = tractionControlLevel
        self.engineBrakeLevel = engineBrakeLevel
        self.antiWheelieLevel = antiWheelieLevel
        self.notes = notes
        self.updatedAt = updatedAt
    }
}
