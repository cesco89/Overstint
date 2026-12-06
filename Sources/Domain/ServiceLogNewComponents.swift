import Foundation
import SwiftData

/// Components created from the Add Service screen: drafts until the service is saved.
enum ServiceLogNewComponents {
    /// Inserts the draft components into `context` and the vehicle's component list. Call only when the service
    /// is saved and its category resets components; returns their ids in order.
    @MainActor
    @discardableResult
    static func attach(_ drafts: [MaintenanceComponent], to vehicle: Vehicle, in context: ModelContext) -> [UUID] {
        for component in drafts where !vehicle.components.contains(where: { $0.id == component.id }) {
            context.insert(component)
            component.vehicle = vehicle
            vehicle.components.append(component)
        }
        return drafts.map(\.id)
    }
}
