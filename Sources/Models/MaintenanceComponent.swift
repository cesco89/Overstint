import Foundation
import SwiftData

/// Cyclical maintenance or racing wear component tracked by usage, time, and/or tire heat cycles.
@Model final class MaintenanceComponent {
    var id: UUID
    var vehicle: Vehicle?
    var name: String
    var category: ComponentCategory
    var triggerMode: TriggerMode
    var usageInterval: Double?
    var timeIntervalMonths: Int?
    var lastResetCounter: Double
    var lastResetDate: Date

    // Seasonal / wheel-set pause tracking
    var isPaused: Bool = false
    var accumulatedUsageBeforePause: Double = 0

    // Track multiplier and tire heat-cycle tracking
    var trackWearMultiplier: Double = 1.0
    var trackWearBonusUsage: Double = 0
    var maxHeatCycles: Int?
    var currentHeatCycles: Int = 0
    var tireCompound: String?
    var usesTireWarmers: Bool = false
    var dominantWearSide: TireWearSide?

    // Metadata and thresholds
    var warningThresholdPct: Double = 0.85
    var partNumber: String?
    var technicalSpec: String?
    var purchaseURL: String?
    var isActive: Bool = true

    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        name: String,
        category: ComponentCategory = .custom,
        triggerMode: TriggerMode = .bothFirstWins,
        usageInterval: Double? = nil,
        timeIntervalMonths: Int? = nil,
        lastResetCounter: Double = 0,
        lastResetDate: Date = .now,
        isPaused: Bool = false,
        accumulatedUsageBeforePause: Double = 0,
        trackWearMultiplier: Double = 1.0,
        trackWearBonusUsage: Double = 0,
        maxHeatCycles: Int? = nil,
        currentHeatCycles: Int = 0,
        tireCompound: String? = nil,
        usesTireWarmers: Bool = false,
        dominantWearSide: TireWearSide? = nil,
        warningThresholdPct: Double = 0.85,
        partNumber: String? = nil,
        technicalSpec: String? = nil,
        purchaseURL: String? = nil,
        isActive: Bool = true
    ) {
        self.id = id
        self.vehicle = vehicle
        self.name = name
        self.category = category
        self.triggerMode = triggerMode
        self.usageInterval = usageInterval
        self.timeIntervalMonths = timeIntervalMonths
        self.lastResetCounter = lastResetCounter
        self.lastResetDate = lastResetDate
        self.isPaused = isPaused
        self.accumulatedUsageBeforePause = accumulatedUsageBeforePause
        self.trackWearMultiplier = trackWearMultiplier
        self.trackWearBonusUsage = trackWearBonusUsage
        self.maxHeatCycles = maxHeatCycles
        self.currentHeatCycles = currentHeatCycles
        self.tireCompound = tireCompound
        self.usesTireWarmers = usesTireWarmers
        self.dominantWearSide = dominantWearSide
        self.warningThresholdPct = warningThresholdPct
        self.partNumber = partNumber
        self.technicalSpec = technicalSpec
        self.purchaseURL = purchaseURL
        self.isActive = isActive
    }
}
