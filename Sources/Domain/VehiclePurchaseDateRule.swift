import Foundation

/// Purchase date of a vehicle: time-wear reference for track-only vehicles (no registration).
/// Changing it never recalculates existing components; it only affects components created afterwards.
enum VehiclePurchaseDateRule: Sendable {
    /// The field is shown only where the age rule uses it (track-only vehicles).
    static func isShown(for trackUsageMode: TrackUsageMode) -> Bool {
        trackUsageMode == .trackOnly
    }

    /// A date after `referenceDate` becomes the start of that day; nil stays nil (unknown).
    static func sanitized(_ date: Date?, referenceDate: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let date else { return nil }
        return date > referenceDate ? calendar.startOfDay(for: referenceDate) : date
    }

    /// Stores the sanitized date. Components are not touched.
    static func set(
        _ date: Date?,
        on vehicle: Vehicle,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        vehicle.purchaseDate = sanitized(date, referenceDate: referenceDate, calendar: calendar)
    }
}
