import Foundation
import SwiftData

/// Represents a period during which a vehicle is placed in seasonal storage (e.g., winter layup).
/// Used by `ProjectionEngine` to exclude inactive days from daily usage velocity calculations.
struct SeasonalStorageInterval: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var startDate: Date
    var endDate: Date?

    init(id: UUID = UUID(), startDate: Date, endDate: Date? = nil) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
    }

    /// Returns the overlapping duration in seconds between this storage interval and `[windowStart, windowEnd]`.
    /// Open intervals (`endDate == nil`) extend through `windowEnd`.
    func durationOverlap(from windowStart: Date, to windowEnd: Date) -> TimeInterval {
        let intervalEnd = endDate ?? windowEnd
        let clampedStart = max(startDate, windowStart)
        let clampedEnd = min(intervalEnd, windowEnd)
        return max(0, clampedEnd.timeIntervalSince(clampedStart))
    }
}

/// Core vehicle entity persisted in SwiftData.
@Model final class Vehicle {
    var id: UUID
    var name: String
    var type: VehicleType
    var trackUsageMode: TrackUsageMode
    var brand: String
    var model: String
    var year: Int
    var licensePlate: String?
    var vin: String?
    var registrationDate: Date?
    /// Purchase date: time-wear reference for track-only vehicles (no registration). nil when unknown.
    var purchaseDate: Date? = nil
    var usageUnit: UsageUnit
    var currentCounter: Double
    var accentHexColor: String
    var visualStyle: VehicleVisualStyle
    var silhouetteCategory: SilhouetteCategory
    var heroImagePath: String?
    var registrationDocumentPath: String? = nil
    var activeSetupID: UUID?
    var technicalNotes: String

    // Seasonal storage state
    var isInSeasonalStorage: Bool = false
    var seasonalStorageStartedAt: Date? = nil
    var seasonalStorageIntervals: [SeasonalStorageInterval] = []

    var createdAt: Date

    // Cascade-deleted child relationships with explicit inverses
    @Relationship(deleteRule: .cascade, inverse: \OdometerLog.vehicle)
    var odometerLogs: [OdometerLog] = []

    @Relationship(deleteRule: .cascade, inverse: \MaintenanceComponent.vehicle)
    var components: [MaintenanceComponent] = []

    @Relationship(deleteRule: .cascade, inverse: \DocumentDeadline.vehicle)
    var deadlines: [DocumentDeadline] = []

    @Relationship(deleteRule: .cascade, inverse: \ServiceLog.vehicle)
    var serviceLogs: [ServiceLog] = []

    @Relationship(deleteRule: .cascade, inverse: \TrackDay.vehicle)
    var trackDays: [TrackDay] = []

    @Relationship(deleteRule: .cascade, inverse: \VehicleSetup.vehicle)
    var setups: [VehicleSetup] = []

    @Relationship(deleteRule: .cascade, inverse: \TrackChecklist.vehicle)
    var checklists: [TrackChecklist] = []

    @Relationship(deleteRule: .cascade, inverse: \MediaAttachment.vehicle)
    var attachments: [MediaAttachment] = []

    init(
        id: UUID = UUID(),
        name: String,
        type: VehicleType = .car,
        trackUsageMode: TrackUsageMode = .roadOnly,
        brand: String = "",
        model: String = "",
        year: Int = Calendar.current.component(.year, from: .now),
        licensePlate: String? = nil,
        vin: String? = nil,
        registrationDate: Date? = nil,
        purchaseDate: Date? = nil,
        usageUnit: UsageUnit? = nil,
        currentCounter: Double = 0,
        accentHexColor: String = "#0A84FF",
        visualStyle: VehicleVisualStyle = .silhouette,
        silhouetteCategory: SilhouetteCategory = .generic,
        heroImagePath: String? = nil,
        registrationDocumentPath: String? = nil,
        activeSetupID: UUID? = nil,
        technicalNotes: String = "",
        isInSeasonalStorage: Bool = false,
        seasonalStorageStartedAt: Date? = nil,
        seasonalStorageIntervals: [SeasonalStorageInterval] = [],
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.trackUsageMode = trackUsageMode
        self.brand = brand
        self.model = model
        self.year = year
        self.licensePlate = licensePlate
        self.vin = vin
        self.registrationDate = registrationDate
        self.purchaseDate = purchaseDate
        self.usageUnit = usageUnit ?? (trackUsageMode == .trackOnly ? .hours : .kilometers)
        self.currentCounter = currentCounter
        self.accentHexColor = accentHexColor
        self.visualStyle = visualStyle
        self.silhouetteCategory = silhouetteCategory
        self.heroImagePath = heroImagePath
        self.registrationDocumentPath = registrationDocumentPath
        self.activeSetupID = activeSetupID
        self.technicalNotes = technicalNotes
        self.isInSeasonalStorage = isInSeasonalStorage
        self.seasonalStorageStartedAt = seasonalStorageStartedAt
        self.seasonalStorageIntervals = seasonalStorageIntervals
        self.createdAt = createdAt
    }
}
