import Foundation
import SwiftData

/// Historical counter reading (kilometers, miles, engine hours, or cycles) for a vehicle.
@Model final class OdometerLog {
    var id: UUID
    var vehicle: Vehicle?
    var value: Double
    var recordedAt: Date
    var source: CounterLogSource
    var note: String?

    init(
        id: UUID = UUID(),
        vehicle: Vehicle? = nil,
        value: Double,
        recordedAt: Date = .now,
        source: CounterLogSource = .manual,
        note: String? = nil
    ) {
        self.id = id
        self.vehicle = vehicle
        self.value = value
        self.recordedAt = recordedAt
        self.source = source
        self.note = note
    }
}
