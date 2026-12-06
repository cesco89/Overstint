import Foundation

/// Immutable `Sendable` snapshot of a `ServiceLog` entry for component cost history and Last Cost Paid lookups.
struct ComponentCostHistoryEntry: Sendable, Hashable, Identifiable {
    var id: UUID
    var date: Date
    var counterAtService: Double
    var title: String
    var category: ServiceCategory
    var performedBy: PerformerType
    var workshopName: String?
    var partsCost: Double
    var laborCost: Double
    var totalCost: Double
    var resetComponentIDs: [UUID]
    /// Components checked (not replaced) by this entry.
    var checkedComponentIDs: [UUID]
    /// True when the entry only checked the component; it is never a replacement.
    var isCheckOnly: Bool
    /// Usage since the previous replacement (vehicle unit); nil when unknown.
    var usageAtReplacement: Double?
    /// Dominant wear when replaced (1.0 = 100 %); nil for services saved before v1.0.2.
    var wearAtReplacement: Double?

    /// Creates a component cost history snapshot entry.
    init(
        id: UUID = UUID(),
        date: Date,
        counterAtService: Double,
        title: String,
        category: ServiceCategory,
        performedBy: PerformerType = .workshop,
        workshopName: String? = nil,
        partsCost: Double = 0,
        laborCost: Double = 0,
        totalCost: Double,
        resetComponentIDs: [UUID] = [],
        usageAtReplacement: Double? = nil,
        wearAtReplacement: Double? = nil,
        checkedComponentIDs: [UUID] = [],
        isCheckOnly: Bool = false
    ) {
        self.id = id
        self.date = date
        self.counterAtService = counterAtService
        self.title = title
        self.category = category
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        self.totalCost = totalCost
        self.resetComponentIDs = resetComponentIDs
        self.usageAtReplacement = usageAtReplacement
        self.wearAtReplacement = wearAtReplacement
        self.checkedComponentIDs = checkedComponentIDs
        self.isCheckOnly = isCheckOnly
    }

    /// Creates a `ComponentCostHistoryEntry` snapshot from a SwiftData `ServiceLog` model.
    init(serviceLog: ServiceLog) {
        self.init(
            id: serviceLog.id,
            date: serviceLog.date,
            counterAtService: serviceLog.counterAtService,
            title: serviceLog.title,
            category: serviceLog.category,
            performedBy: serviceLog.performedBy,
            workshopName: serviceLog.workshopName,
            partsCost: serviceLog.partsCost,
            laborCost: serviceLog.laborCost,
            totalCost: serviceLog.totalCost,
            resetComponentIDs: serviceLog.resetComponentIDs,
            checkedComponentIDs: serviceLog.checkedComponentIDs
        )
    }

    /// Snapshot of `serviceLog` for the history of `componentID`, including its replacement snapshot.
    init(serviceLog: ServiceLog, componentID: UUID) {
        self.init(serviceLog: serviceLog)
        if let snapshot = ComponentHistoryHelper.replacementSnapshot(
            for: componentID,
            resetComponentIDs: serviceLog.resetComponentIDs,
            usages: serviceLog.resetComponentUsages,
            wearFractions: serviceLog.resetComponentWearFractions
        ) {
            usageAtReplacement = snapshot.usage
            wearAtReplacement = snapshot.wear
        } else if !serviceLog.resetComponentIDs.contains(componentID),
                  serviceLog.checkedComponentIDs.contains(componentID) {
            isCheckOnly = true
            if let snapshot = ComponentHistoryHelper.replacementSnapshot(
                for: componentID,
                resetComponentIDs: serviceLog.checkedComponentIDs,
                usages: serviceLog.checkedComponentUsages,
                wearFractions: serviceLog.checkedComponentWearFractions
            ) {
                usageAtReplacement = snapshot.usage
                wearAtReplacement = snapshot.wear
            }
        }
    }
}

/// Stateless helper deriving chronological cost history and automatic Last Cost Paid per component.
enum ComponentHistoryHelper: Sendable {
    /// Returns matching cost history entries for `componentID`, sorted descending by `(date, counterAtService, id.uuidString)`.
    static func costHistory(
        for componentID: UUID,
        from entries: [ComponentCostHistoryEntry]
    ) -> [ComponentCostHistoryEntry] {
        entries
            .filter { $0.resetComponentIDs.contains(componentID) || $0.checkedComponentIDs.contains(componentID) }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date {
                    return lhs.date > rhs.date
                }
                if lhs.counterAtService != rhs.counterAtService {
                    return lhs.counterAtService > rhs.counterAtService
                }
                return lhs.id.uuidString > rhs.id.uuidString
            }
    }

    /// Returns the most recent replacement cost history entry matching `componentID`, or `nil` if none exist.
    /// The cost of a check is not a replacement cost.
    static func lastCostPaid(
        for componentID: UUID,
        from entries: [ComponentCostHistoryEntry]
    ) -> ComponentCostHistoryEntry? {
        costHistory(for: componentID, from: entries).first { !$0.isCheckOnly }
    }

    /// SwiftData `@Model` adapter returning sorted cost history entries for `componentID` from `serviceLogs`.
    static func costHistory(
        for componentID: UUID,
        from serviceLogs: [ServiceLog]
    ) -> [ComponentCostHistoryEntry] {
        let matchingEntries = serviceLogs
            .filter { $0.resetComponentIDs.contains(componentID) || $0.checkedComponentIDs.contains(componentID) }
            .map { ComponentCostHistoryEntry(serviceLog: $0, componentID: componentID) }
        return fillingMissingReplacementUsage(costHistory(for: componentID, from: matchingEntries))
    }

    /// Usage and wear stored for `componentID`; nil when the arrays are not aligned with the ids, the id is
    /// missing or a value is not finite.
    static func replacementSnapshot(
        for componentID: UUID,
        resetComponentIDs: [UUID],
        usages: [Double],
        wearFractions: [Double]
    ) -> (usage: Double, wear: Double)? {
        guard usages.count == resetComponentIDs.count,
              wearFractions.count == resetComponentIDs.count,
              let index = resetComponentIDs.firstIndex(of: componentID) else {
            return nil
        }
        let usage = usages[index]
        let wear = wearFractions[index]
        guard usage.isFinite, wear.isFinite else { return nil }
        return (max(0, usage), max(0, wear))
    }

    /// For entries sorted newest first: a missing usage becomes the odometer difference with the next older
    /// entry when it is not negative. The oldest entry without a snapshot stays unknown.
    static func fillingMissingReplacementUsage(
        _ newestFirst: [ComponentCostHistoryEntry]
    ) -> [ComponentCostHistoryEntry] {
        var result = newestFirst
        for index in result.indices where result[index].usageAtReplacement == nil && !result[index].isCheckOnly {
            guard let olderIndex = result.indices.first(where: { $0 > index && !result[$0].isCheckOnly }) else { continue }
            let difference = result[index].counterAtService - result[olderIndex].counterAtService
            if difference.isFinite, difference >= 0 {
                result[index].usageAtReplacement = difference
            }
        }
        return result
    }

    /// SwiftData `@Model` adapter returning the most recent replacement `ComponentCostHistoryEntry` for `componentID`.
    /// The cost of a check is not a replacement cost.
    static func lastCostPaid(
        for componentID: UUID,
        from serviceLogs: [ServiceLog]
    ) -> ComponentCostHistoryEntry? {
        costHistory(for: componentID, from: serviceLogs).first { !$0.isCheckOnly }
    }
}

/// Stateless helper managing vehicle seasonal storage state and open/closed `SeasonalStorageInterval`s
/// with semantics matching `ProjectionEngine.project(...)`.
enum SeasonalStorageHelper: Sendable {
    /// Places `vehicle` into seasonal storage idempotently and opens a `SeasonalStorageInterval`.
    static func enterStorage(vehicle: Vehicle, at date: Date = .now) {
        guard !vehicle.isInSeasonalStorage else { return }

        vehicle.isInSeasonalStorage = true
        vehicle.seasonalStorageStartedAt = date

        if !vehicle.seasonalStorageIntervals.contains(where: { $0.endDate == nil }) {
            var intervals = vehicle.seasonalStorageIntervals
            intervals.append(SeasonalStorageInterval(startDate: date, endDate: nil))
            vehicle.seasonalStorageIntervals = intervals
        }
    }

    /// Removes `vehicle` from seasonal storage idempotently and closes all open `SeasonalStorageInterval`s.
    static func exitStorage(vehicle: Vehicle, at date: Date = .now) {
        guard vehicle.isInSeasonalStorage else { return }

        var intervals = vehicle.seasonalStorageIntervals
        var closedAny = false
        for index in intervals.indices where intervals[index].endDate == nil {
            let startDate = intervals[index].startDate
            intervals[index].endDate = max(startDate, date)
            closedAny = true
        }

        if !closedAny, let startedAt = vehicle.seasonalStorageStartedAt {
            intervals.append(
                SeasonalStorageInterval(
                    startDate: startedAt,
                    endDate: max(startedAt, date)
                )
            )
        }

        vehicle.seasonalStorageIntervals = intervals
        vehicle.isInSeasonalStorage = false
        vehicle.seasonalStorageStartedAt = nil
    }

    /// Toggles `vehicle` seasonal storage state at `date`.
    static func toggleStorage(vehicle: Vehicle, at date: Date = .now) {
        if vehicle.isInSeasonalStorage {
            exitStorage(vehicle: vehicle, at: date)
        } else {
            enterStorage(vehicle: vehicle, at: date)
        }
    }

    /// Returns whole calendar days elapsed since the current seasonal storage period started, or `nil` when active/not stored.
    static func activeStorageDurationDays(
        for vehicle: Vehicle,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Int? {
        guard vehicle.isInSeasonalStorage else { return nil }

        let startDate = vehicle.seasonalStorageStartedAt
            ?? vehicle.seasonalStorageIntervals.last(where: { $0.endDate == nil })?.startDate
        guard let startDate else { return 0 }

        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: startDate),
            to: calendar.startOfDay(for: referenceDate)
        ).day ?? 0
        return max(0, days)
    }
}

/// Stateless helper handling transitions between `TrackUsageMode` values without duplicating track setups or checklists.
enum VehicleUsageModeHelper: Sendable {
    /// Updates `vehicle.trackUsageMode` and lazily provisions a Road Baseline setup and Pre/Post-Track checklists
    /// via `PresetFactory` when entering `.mixedRoadAndTrack` or `.trackOnly` if they do not yet exist.
    static func updateUsageMode(
        vehicle: Vehicle,
        to newMode: TrackUsageMode,
        language: AppLanguage? = nil,
        bundle: Bundle = .main,
        referenceDate: Date = .now
    ) {
        vehicle.trackUsageMode = newMode

        guard newMode != .roadOnly else { return }
        guard vehicle.setups.isEmpty || vehicle.checklists.isEmpty else { return }

        let presetBundle = PresetFactory.makePresets(
            vehicleType: vehicle.type,
            trackUsageMode: newMode,
            usageUnit: vehicle.usageUnit,
            language: language,
            bundle: bundle
        )

        if vehicle.setups.isEmpty, let setupPreset = presetBundle.roadBaselineSetup {
            let baseline = VehicleSetup(
                vehicle: vehicle,
                name: setupPreset.localizedName,
                isRoadBaseline: setupPreset.isRoadBaseline,
                updatedAt: referenceDate
            )
            vehicle.setups.append(baseline)
            vehicle.activeSetupID = baseline.id
        }

        if vehicle.checklists.isEmpty {
            for checklistPreset in presetBundle.checklists {
                let checklist = TrackChecklist(
                    vehicle: vehicle,
                    title: checklistPreset.localizedTitle,
                    phase: checklistPreset.phase
                )
                for itemPreset in checklistPreset.items {
                    let item = ChecklistItem(
                        checklist: checklist,
                        title: itemPreset.localizedTitle,
                        torqueSpecNm: itemPreset.torqueSpecNm,
                        isChecked: false,
                        sortOrder: itemPreset.sortOrder
                    )
                    checklist.items.append(item)
                }
                vehicle.checklists.append(checklist)
            }
        }
    }
}
