import Foundation

/// Restoring the wear that components had before a deleted service (user choice, never automatic).
///
/// Rules, for the log L being deleted and each component C in `L.resetComponentIDs` (deduplicated, in order):
/// 1. C is eligible only when it is still in `vehicle.components`, L stored a replacement snapshot for it,
///    it is unchanged since L (`lastResetCounter == L.counterAtService` and `lastResetDate == L.date`: a later
///    wear edit, resume after pause or service changes them) and no other log of the vehicle containing C has
///    `date >= L.date` (a newer or same-day service of C wins).
/// 2. An eligible C gets `used = snapshot.usage + usage counted since`, and as last service date the date of the
///    newest other log containing C older than L. Without such a log the date stays as it is, except for a
///    time-only component, which is not eligible (its previous date is unknown).
/// 3. Heat cycles are not restored (no snapshot exists).
/// 4. Ineligible components keep their current wear.
enum ServiceLogWearRestore: Sendable {
    struct Restore: Sendable, Hashable {
        let componentID: UUID
        let used: Double
        let lastServiceDate: Date
    }

    struct Outcome: Sendable, Hashable {
        let restores: [Restore]
        /// Reset components whose wear cannot be restored (kept as is).
        let keptComponentIDs: [UUID]
    }

    static func outcome(for log: ServiceLog, vehicle: Vehicle) -> Outcome {
        let componentsByID = Dictionary(
            vehicle.components.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let otherLogs = vehicle.serviceLogs.filter { $0.id != log.id }

        var seenIDs = Set<UUID>()
        var restores: [Restore] = []
        var keptIDs: [UUID] = []

        for componentID in log.resetComponentIDs {
            guard seenIDs.insert(componentID).inserted,
                  let component = componentsByID[componentID] else {
                continue
            }

            let logsWithComponent = otherLogs.filter { $0.resetComponentIDs.contains(componentID) }
            guard let snapshot = ComponentHistoryHelper.replacementSnapshot(
                for: componentID,
                resetComponentIDs: log.resetComponentIDs,
                usages: log.resetComponentUsages,
                wearFractions: log.resetComponentWearFractions
            ),
                  component.lastResetCounter == log.counterAtService,
                  component.lastResetDate == log.date,
                  !logsWithComponent.contains(where: { $0.date >= log.date }) else {
                keptIDs.append(componentID)
                continue
            }

            let previousDate = logsWithComponent.map(\.date).max()
            let lastServiceDate: Date
            if let previousDate {
                lastServiceDate = previousDate
            } else if component.triggerMode == .timeOnly {
                keptIDs.append(componentID)
                continue
            } else {
                lastServiceDate = component.lastResetDate
            }

            let usageSince = WearEngine.evaluate(
                component: component,
                currentCounter: vehicle.currentCounter,
                usageUnit: vehicle.usageUnit
            ).effectiveUsage
            restores.append(
                Restore(
                    componentID: componentID,
                    used: snapshot.usage + usageSince,
                    lastServiceDate: lastServiceDate
                )
            )
        }

        return Outcome(restores: restores, keptComponentIDs: keptIDs)
    }

    static func apply(_ restores: [Restore], to vehicle: Vehicle) {
        for restore in restores {
            guard let component = vehicle.components.first(where: { $0.id == restore.componentID }) else {
                continue
            }
            ComponentWearBaseline.applyCorrection(
                used: restore.used,
                lastServiceDate: restore.lastServiceDate,
                currentHeatCycles: nil,
                to: component,
                currentCounter: vehicle.currentCounter
            )
        }
    }
}
