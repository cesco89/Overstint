import Foundation
import SwiftData

/// Filter options for querying the 3-in-1 service logbook timeline.
enum ServiceLogFilter: String, CaseIterable, Sendable, Hashable, Identifiable {
    case all
    case ordinary
    case generalMaintenance
    case unexpectedRepair
    case warranty

    var id: String { rawValue }

    /// Localization key in `Localizable.xcstrings` for this filter pill.
    var localizationKey: String {
        switch self {
        case .all: "service.filter.all"
        case .ordinary: ServiceCategory.ordinary.localizationKey
        case .generalMaintenance: ServiceCategory.generalMaintenance.localizationKey
        case .unexpectedRepair: ServiceCategory.unexpectedRepair.localizationKey
        case .warranty: ServiceCategory.warranty.localizationKey
        }
    }

    /// Matching `ServiceCategory`, or `nil` when showing all logbook entries.
    var serviceCategory: ServiceCategory? {
        switch self {
        case .all: nil
        case .ordinary: .ordinary
        case .generalMaintenance: .generalMaintenance
        case .unexpectedRepair: .unexpectedRepair
        case .warranty: .warranty
        }
    }
}

/// Active manufacturer or extended warranty coverage surfaced during unexpected repair logging.
struct ActiveWarrantyCoverage: Sendable, Hashable, Identifiable {
    let id: UUID
    let kind: DeadlineKind
    let title: String
    let expiryDate: Date
    let counterLimit: Double?
    let daysRemaining: Int?
    let usageRemaining: Double?

    /// Creates an active warranty coverage descriptor.
    init(
        id: UUID,
        kind: DeadlineKind,
        title: String,
        expiryDate: Date,
        counterLimit: Double?,
        daysRemaining: Int?,
        usageRemaining: Double?
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.expiryDate = expiryDate
        self.counterLimit = counterLimit
        self.daysRemaining = daysRemaining
        self.usageRemaining = usageRemaining
    }
}

/// Immutable `Sendable` draft capturing all inputs for creating a 3-in-1 `ServiceLog` entry.
struct ServiceLogDraft: Sendable, Hashable {
    var category: ServiceCategory
    var title: String
    var date: Date
    var counterAtService: Double
    var performedBy: PerformerType
    var workshopName: String?
    var partsCost: Double
    var laborCost: Double
    var totalCostOverride: Double?
    /// Components replaced by the entry (wear reset). An ID also listed in `checkedComponentIDs` counts as replaced.
    var resetComponentIDs: [UUID]
    /// Components only checked (linked to their history, wear unchanged). Honoured for repair and warranty only.
    var checkedComponentIDs: [UUID]
    var symptomDescription: String?
    var downtimeDays: Int?
    var warrantyType: WarrantyClaimType?
    var claimNumber: String?
    var coveredValueEstimate: Double?
    var notes: String?
    var attachmentPaths: [String]

    /// Creates a 3-in-1 service log draft with sensible defaults for optional category fields.
    init(
        category: ServiceCategory,
        title: String,
        date: Date = .now,
        counterAtService: Double,
        performedBy: PerformerType = .workshop,
        workshopName: String? = nil,
        partsCost: Double = 0,
        laborCost: Double = 0,
        totalCostOverride: Double? = nil,
        resetComponentIDs: [UUID] = [],
        checkedComponentIDs: [UUID] = [],
        symptomDescription: String? = nil,
        downtimeDays: Int? = nil,
        warrantyType: WarrantyClaimType? = nil,
        claimNumber: String? = nil,
        coveredValueEstimate: Double? = nil,
        notes: String? = nil,
        attachmentPaths: [String] = []
    ) {
        self.category = category
        self.title = title
        self.date = date
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        self.totalCostOverride = totalCostOverride
        self.resetComponentIDs = resetComponentIDs
        self.checkedComponentIDs = checkedComponentIDs
        self.symptomDescription = symptomDescription
        self.downtimeDays = downtimeDays
        self.warrantyType = warrantyType
        self.claimNumber = claimNumber
        self.coveredValueEstimate = coveredValueEstimate
        self.notes = notes
        self.attachmentPaths = attachmentPaths
    }
}

/// Optional AI-extracted prefill payload consumed by `AddServiceLogView` in Phase 4 (`InvoiceParserAI`, `QuickEntryAI`).
struct ServiceLogAIPrefill: Sendable, Hashable {
    var category: ServiceCategory?
    var title: String?
    var date: Date?
    var counterAtService: Double?
    var performedBy: PerformerType?
    var workshopName: String?
    var partsCost: Double?
    var laborCost: Double?
    var totalCostOverride: Double?
    var matchedComponentIDs: [UUID]
    var symptomDescription: String?
    var downtimeDays: Int?
    var warrantyType: WarrantyClaimType?
    var claimNumber: String?
    var coveredValueEstimate: Double?
    var notes: String?
    var attachmentPaths: [String]

    /// Creates an optional AI prefill payload for `AddServiceLogView`.
    init(
        category: ServiceCategory? = nil,
        title: String? = nil,
        date: Date? = nil,
        counterAtService: Double? = nil,
        performedBy: PerformerType? = nil,
        workshopName: String? = nil,
        partsCost: Double? = nil,
        laborCost: Double? = nil,
        totalCostOverride: Double? = nil,
        matchedComponentIDs: [UUID] = [],
        symptomDescription: String? = nil,
        downtimeDays: Int? = nil,
        warrantyType: WarrantyClaimType? = nil,
        claimNumber: String? = nil,
        coveredValueEstimate: Double? = nil,
        notes: String? = nil,
        attachmentPaths: [String] = []
    ) {
        self.category = category
        self.title = title
        self.date = date
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        self.totalCostOverride = totalCostOverride
        self.matchedComponentIDs = matchedComponentIDs
        self.symptomDescription = symptomDescription
        self.downtimeDays = downtimeDays
        self.warrantyType = warrantyType
        self.claimNumber = claimNumber
        self.coveredValueEstimate = coveredValueEstimate
        self.notes = notes
        self.attachmentPaths = attachmentPaths
    }
}

/// Result returned by `ServiceLogEngine.createServiceLog(...)` summarizing persisted SwiftData mutations.
struct ServiceLogCreationResult {
    let serviceLog: ServiceLog
    let resetComponents: [MaintenanceComponent]
    let insertedOdometerLog: OdometerLog?
}

/// Stateless domain engine managing 3-in-1 service log creation, batch component resets,
/// forward odometer sync, active warranty detection, attachment cleanup paths, and Logbook queries.
enum ServiceLogEngine: Sendable {
    // MARK: - Warranty Coverage Detection

    /// Evaluates warranty deadline snapshots against `currentCounter` and `referenceDate` via `BureaucracyEngine`,
    /// returning active manufacturer and extended warranty coverages sorted by earliest expiry date.
    static func activeWarrantyCoverages(
        from snapshots: [(id: UUID, kind: DeadlineKind, title: String, expiryDate: Date, counterLimit: Double?)],
        currentCounter: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [ActiveWarrantyCoverage] {
        let normalizedCounter = nonNegative(currentCounter)
        return snapshots
            .filter { $0.kind == .warrantyManufacturer || $0.kind == .warrantyExtended }
            .compactMap { snapshot in
                let status = BureaucracyEngine.evaluateWarranty(
                    expiryDate: snapshot.expiryDate,
                    counterLimit: snapshot.counterLimit,
                    currentCounter: normalizedCounter,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
                guard status.isCovered else { return nil }
                return ActiveWarrantyCoverage(
                    id: snapshot.id,
                    kind: snapshot.kind,
                    title: snapshot.title,
                    expiryDate: snapshot.expiryDate,
                    counterLimit: snapshot.counterLimit,
                    daysRemaining: status.daysRemaining,
                    usageRemaining: status.usageRemaining
                )
            }
            .sorted { lhs, rhs in
                if lhs.expiryDate != rhs.expiryDate {
                    return lhs.expiryDate < rhs.expiryDate
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    /// SwiftData `@Model` adapter returning active warranty coverages for `vehicle` at `date` and optional `counter`.
    static func activeWarrantyCoverages(
        for vehicle: Vehicle,
        at date: Date = .now,
        counter: Double? = nil,
        calendar: Calendar = .current
    ) -> [ActiveWarrantyCoverage] {
        let snapshots = vehicle.deadlines.map { deadline in
            (
                id: deadline.id,
                kind: deadline.kind,
                title: deadline.title,
                expiryDate: deadline.expiryDate,
                counterLimit: deadline.counterLimit
            )
        }
        return activeWarrantyCoverages(
            from: snapshots,
            currentCounter: counter ?? vehicle.currentCounter,
            referenceDate: date,
            calendar: calendar
        )
    }

    // MARK: - Cost & 3-in-1 Creation

    /// Computes final out-of-pocket total cost: clamps negatives to `0`, honors explicit override,
    /// defaults `.warranty` claims to `0.0`, and otherwise sums parts and labor.
    static func resolveTotalCost(
        category: ServiceCategory,
        partsCost: Double,
        laborCost: Double,
        totalCostOverride: Double?
    ) -> Double {
        if let totalCostOverride {
            return nonNegative(totalCostOverride)
        }
        if category == .warranty {
            return 0.0
        }
        return nonNegative(partsCost) + nonNegative(laborCost)
    }

    /// Every category can link the components the intervention touched; no selection = plain entry.
    /// Ordinary / General Maintenance links are Replaced; repair / warranty links are Replaced or Checked.
    /// Exhaustive on purpose: a new category must decide.
    static func resetsComponents(_ category: ServiceCategory) -> Bool {
        switch category {
        case .ordinary, .generalMaintenance, .unexpectedRepair, .warranty: true
        }
    }

    /// Categories where a linked component can be Checked (history link, wear unchanged) instead of Replaced.
    static func offersCheckOnly(_ category: ServiceCategory) -> Bool {
        switch category {
        case .unexpectedRepair, .warranty: true
        case .ordinary, .generalMaintenance: false
        }
    }

    /// Categories where components are suggested automatically (AI matching, title from names).
    static func suggestsComponents(_ category: ServiceCategory) -> Bool {
        switch category {
        case .ordinary, .generalMaintenance: true
        case .unexpectedRepair, .warranty: false
        }
    }

    /// Creates a 3-in-1 `ServiceLog`, batch-resets selected components for categories where `resetsComponents` is true via `WearEngine`,
    /// syncs `vehicle.currentCounter` upward with an `OdometerLog(source: .serviceLog)`, and links `MediaAttachment`s.
    @discardableResult
    static func createServiceLog(
        draft: ServiceLogDraft,
        for vehicle: Vehicle,
        in modelContext: ModelContext,
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> ServiceLogCreationResult {
        let trimmedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty
            ? L10n.string(draft.category.localizationKey, language: language, bundle: bundle)
            : trimmedTitle

        let resolvedCounter = nonNegative(draft.counterAtService)
        let resolvedPartsCost = nonNegative(draft.partsCost)
        let resolvedLaborCost = nonNegative(draft.laborCost)
        let resolvedOverride = draft.totalCostOverride.map(nonNegative)
        let resolvedTotalCost = resolveTotalCost(
            category: draft.category,
            partsCost: resolvedPartsCost,
            laborCost: resolvedLaborCost,
            totalCostOverride: resolvedOverride
        )

        let componentsByID = Dictionary(
            vehicle.components.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var seenResetIDs = Set<UUID>()
        var resolvedResetIDs: [UUID] = []
        var resetComponents: [MaintenanceComponent] = []
        if resetsComponents(draft.category) {
            for componentID in draft.resetComponentIDs {
                guard seenResetIDs.insert(componentID).inserted,
                      let component = componentsByID[componentID] else {
                    continue
                }
                resolvedResetIDs.append(componentID)
                resetComponents.append(component)
            }
        }

        // Checked components are only linked: never reset, never also replaced.
        var resolvedCheckedIDs: [UUID] = []
        var checkedComponents: [MaintenanceComponent] = []
        if offersCheckOnly(draft.category) {
            var seenCheckedIDs = Set<UUID>()
            for componentID in draft.checkedComponentIDs {
                guard !seenResetIDs.contains(componentID),
                      seenCheckedIDs.insert(componentID).inserted,
                      let component = componentsByID[componentID] else {
                    continue
                }
                resolvedCheckedIDs.append(componentID)
                checkedComponents.append(component)
            }
        }

        // Snapshot before WearEngine.reset zeroes the baseline: the component history shows it.
        let resetEvaluations = resetComponents.map { component in
            WearEngine.evaluate(
                component: component,
                currentCounter: resolvedCounter,
                usageUnit: vehicle.usageUnit,
                referenceDate: draft.date
            )
        }

        let checkedEvaluations = checkedComponents.map { component in
            WearEngine.evaluate(
                component: component,
                currentCounter: resolvedCounter,
                usageUnit: vehicle.usageUnit,
                referenceDate: draft.date
            )
        }

        let resolvedSymptom = draft.category == .unexpectedRepair
            ? sanitizedOptionalString(draft.symptomDescription)
            : nil
        let resolvedDowntime = draft.category == .unexpectedRepair
            ? draft.downtimeDays.map { max(0, $0) }
            : nil
        let resolvedWarrantyType: WarrantyClaimType? = draft.category == .warranty
            ? draft.warrantyType
            : nil
        let resolvedClaimNumber = draft.category == .warranty
            ? sanitizedOptionalString(draft.claimNumber)
            : nil
        let resolvedCoveredValue = draft.category == .warranty
            ? draft.coveredValueEstimate.map(nonNegative)
            : nil

        let serviceLog = ServiceLog(
            vehicle: vehicle,
            category: draft.category,
            title: resolvedTitle,
            date: draft.date,
            counterAtService: resolvedCounter,
            performedBy: draft.performedBy,
            workshopName: sanitizedOptionalString(draft.workshopName),
            partsCost: resolvedPartsCost,
            laborCost: resolvedLaborCost,
            totalCost: resolvedTotalCost,
            resetComponentIDs: resolvedResetIDs,
            resetComponentUsages: resetEvaluations.map(\.effectiveUsage),
            resetComponentWearFractions: resetEvaluations.map(\.criticalIndex),
            checkedComponentIDs: resolvedCheckedIDs,
            checkedComponentUsages: checkedEvaluations.map(\.effectiveUsage),
            checkedComponentWearFractions: checkedEvaluations.map(\.criticalIndex),
            symptomDescription: resolvedSymptom,
            downtimeDays: resolvedDowntime,
            warrantyType: resolvedWarrantyType,
            claimNumber: resolvedClaimNumber,
            coveredValueEstimate: resolvedCoveredValue,
            notes: sanitizedOptionalString(draft.notes)
        )

        modelContext.insert(serviceLog)
        if !vehicle.serviceLogs.contains(where: { $0.id == serviceLog.id }) {
            vehicle.serviceLogs.append(serviceLog)
        }

        for component in resetComponents {
            WearEngine.reset(component: component, at: resolvedCounter, date: draft.date)
        }

        let insertedOdometerLog: OdometerLog?
        if resolvedCounter > vehicle.currentCounter {
            vehicle.currentCounter = resolvedCounter
            let odometerLog = OdometerLog(
                vehicle: vehicle,
                value: resolvedCounter,
                recordedAt: draft.date,
                source: .serviceLog,
                note: resolvedTitle
            )
            modelContext.insert(odometerLog)
            if !vehicle.odometerLogs.contains(where: { $0.id == odometerLog.id }) {
                vehicle.odometerLogs.append(odometerLog)
            }
            insertedOdometerLog = odometerLog
        } else {
            insertedOdometerLog = nil
        }

        for relativePath in sanitizedUniquePaths(draft.attachmentPaths) {
            // Keep attachment.vehicle = nil so deleting a single ServiceLog cascades cleanly without touching Vehicle.attachments.
            let attachment = MediaAttachment(
                relativePath: relativePath,
                createdAt: draft.date,
                vehicle: nil,
                serviceLog: serviceLog
            )
            modelContext.insert(attachment)
            if !serviceLog.attachments.contains(where: { $0.id == attachment.id }) {
                serviceLog.attachments.append(attachment)
            }
        }

        return ServiceLogCreationResult(
            serviceLog: serviceLog,
            resetComponents: resetComponents,
            insertedOdometerLog: insertedOdometerLog
        )
    }

    // MARK: - Deletion & Logbook Filtering

    /// Returns deduplicated, non-empty relative media paths attached to `log`.
    static func collectAttachmentPaths(for log: ServiceLog) -> [String] {
        sanitizedUniquePaths(log.attachments.map(\.relativePath))
    }

    /// Deletes `log` from `vehicle` and `modelContext`, persists the deletion, and returns
    /// associated `MediaAttachment` relative paths for post-save `LocalMediaStore` cleanup.
    @discardableResult
    static func deleteServiceLog(
        _ log: ServiceLog,
        from vehicle: Vehicle?,
        restoringWear: Bool = false,
        in modelContext: ModelContext
    ) throws -> [String] {
        let attachmentPaths = collectAttachmentPaths(for: log)
        let targetID = log.id

        // Explicit user choice only: default keeps the current wear.
        if restoringWear, let vehicle {
            let outcome = ServiceLogWearRestore.outcome(for: log, vehicle: vehicle)
            ServiceLogWearRestore.apply(outcome.restores, to: vehicle)
        }

        vehicle?.serviceLogs.removeAll { $0.id == targetID }
        if let ownerVehicle = log.vehicle, ownerVehicle.id != vehicle?.id {
            ownerVehicle.serviceLogs.removeAll { $0.id == targetID }
        }

        modelContext.delete(log)
        try modelContext.save()
        return attachmentPaths
    }

    /// Filters service logs by category and case-insensitive search text across key fields,
    /// sorted descending by `(date, counterAtService, id.uuidString)`.
    static func filteredAndSortedLogs(
        _ logs: [ServiceLog],
        filter: ServiceLogFilter = .all,
        searchText: String = ""
    ) -> [ServiceLog] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        return logs
            .filter { log in
                if let targetCategory = filter.serviceCategory, log.category != targetCategory {
                    return false
                }
                guard !query.isEmpty else { return true }
                let searchableFields: [String?] = [
                    log.title,
                    log.workshopName,
                    log.notes,
                    log.symptomDescription,
                    log.claimNumber
                ]
                return searchableFields.contains { field in
                    field?.localizedCaseInsensitiveContains(query) == true
                }
            }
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

    // MARK: - Private Helpers

    private static func nonNegative(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }

    private static func sanitizedOptionalString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func sanitizedUniquePaths(_ rawPaths: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in rawPaths {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }
}
