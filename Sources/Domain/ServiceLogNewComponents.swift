import Foundation
import SwiftData

/// Components created from the Add Service screen: drafts until the service is saved.
enum ServiceLogNewComponents {
    /// Inserts the draft components into `context` and the vehicle's component list. Call only when the service
    /// is saved and its category resets components; returns their ids in order.
    @MainActor
    @discardableResult
    static func attach(_ drafts: [MaintenanceComponent], to vehicle: Vehicle, in context: ModelContext) -> [UUID] {
        for component in drafts {
            // A rolled-back attempt can leave its discarded copy in the in-memory list: drop it so a retry inserts afresh.
            vehicle.components.removeAll {
                $0.id == component.id && ($0.isDeleted || $0.modelContext == nil || $0.modelContext !== context)
            }
            guard !vehicle.components.contains(where: { $0.id == component.id }) else { continue }
            context.insert(component)
            component.vehicle = vehicle
            vehicle.components.append(component)
        }
        return drafts.map(\.id)
    }

    /// A new unmanaged copy of `draft` (same id and values, no vehicle).
    static func copy(of draft: MaintenanceComponent) -> MaintenanceComponent {
        MaintenanceComponent(
            id: draft.id,
            vehicle: nil,
            name: draft.name,
            category: draft.category,
            triggerMode: draft.triggerMode,
            usageInterval: draft.usageInterval,
            timeIntervalMonths: draft.timeIntervalMonths,
            lastResetCounter: draft.lastResetCounter,
            lastResetDate: draft.lastResetDate,
            isPaused: draft.isPaused,
            accumulatedUsageBeforePause: draft.accumulatedUsageBeforePause,
            trackWearMultiplier: draft.trackWearMultiplier,
            trackWearBonusUsage: draft.trackWearBonusUsage,
            maxHeatCycles: draft.maxHeatCycles,
            currentHeatCycles: draft.currentHeatCycles,
            tireCompound: draft.tireCompound,
            usesTireWarmers: draft.usesTireWarmers,
            dominantWearSide: draft.dominantWearSide,
            warningThresholdPct: draft.warningThresholdPct,
            partNumber: draft.partNumber,
            technicalSpec: draft.technicalSpec,
            purchaseURL: draft.purchaseURL,
            isActive: draft.isActive
        )
    }

    /// Attaches fresh copies of the drafts. The drafts are never inserted, so a rolled-back attempt can be retried.
    @MainActor
    @discardableResult
    static func attachCopies(of drafts: [MaintenanceComponent], to vehicle: Vehicle, in context: ModelContext) -> [UUID] {
        attach(drafts.map(copy(of:)), to: vehicle, in: context)
    }
}
