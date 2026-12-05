import Foundation
import SwiftData

/// Traffic-light urgency bucket used to group actionable dashboard items.
enum DashboardPriorityBucket: String, CaseIterable, Sendable, Hashable {
    case overdue
    case upcoming
    case healthy
}

/// Discriminated payload for an item displayed on the traffic-light dashboard.
enum DashboardItemKind: Sendable, Hashable {
    case component(
        componentID: UUID,
        category: ComponentCategory,
        evaluation: WearEvaluation,
        projection: ProjectionResult,
        isPaused: Bool
    )
    case deadline(
        deadlineID: UUID,
        kind: DeadlineKind,
        expiryDate: Date,
        daysRemaining: Int,
        isSuspended: Bool,
        warrantyStatus: BureaucracyEngine.WarrantyStatus?
    )
}

/// Pure `Sendable` presentation item produced by `DashboardEngine.evaluate(...)`.
struct DashboardItem: Identifiable, Sendable, Hashable {
    let id: String
    let vehicleID: UUID
    let vehicleName: String
    let vehicleAccentHexColor: String
    let vehicleUsageUnit: UsageUnit
    let isVehicleInSeasonalStorage: Bool
    let title: String
    let bucket: DashboardPriorityBucket
    let urgencyScore: Double
    let kind: DashboardItemKind

    /// Returns `true` when this item represents a paused component or a suspended insurance policy.
    var isPausedOrSuspended: Bool {
        switch kind {
        case let .component(_, _, _, _, isPaused):
            isPaused
        case let .deadline(_, _, _, _, isSuspended, _):
            isSuspended
        }
    }
}

/// Pure `Sendable` snapshot containing prioritized traffic-light buckets for the dashboard.
struct DashboardSnapshot: Sendable, Hashable {
    let overdueItems: [DashboardItem]
    let upcomingItems: [DashboardItem]
    let healthyItems: [DashboardItem]
    let vehicleCount: Int
    let filteredVehicleID: UUID?

    var totalItemCount: Int {
        overdueItems.count + upcomingItems.count + healthyItems.count
    }

    var alertCount: Int {
        overdueItems.count + upcomingItems.count
    }

    var isEmpty: Bool {
        totalItemCount == 0
    }
}

/// Pure `Sendable` snapshot of a `MaintenanceComponent` for `DashboardEngine`.
struct DashboardComponentInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var name: String
    var category: ComponentCategory
    var triggerMode: TriggerMode
    var usageInterval: Double?
    var timeIntervalMonths: Int?
    var lastResetCounter: Double
    var lastResetDate: Date
    var isPaused: Bool
    var accumulatedUsageBeforePause: Double
    var trackWearBonusUsage: Double
    var maxHeatCycles: Int?
    var currentHeatCycles: Int
    var warningThresholdPct: Double
    var isActive: Bool

    init(
        id: UUID = UUID(),
        name: String,
        category: ComponentCategory = .custom,
        triggerMode: TriggerMode = .bothFirstWins,
        usageInterval: Double? = nil,
        timeIntervalMonths: Int? = nil,
        lastResetCounter: Double = 0,
        lastResetDate: Date,
        isPaused: Bool = false,
        accumulatedUsageBeforePause: Double = 0,
        trackWearBonusUsage: Double = 0,
        maxHeatCycles: Int? = nil,
        currentHeatCycles: Int = 0,
        warningThresholdPct: Double = 0.85,
        isActive: Bool = true
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.triggerMode = triggerMode
        self.usageInterval = usageInterval
        self.timeIntervalMonths = timeIntervalMonths
        self.lastResetCounter = lastResetCounter
        self.lastResetDate = lastResetDate
        self.isPaused = isPaused
        self.accumulatedUsageBeforePause = accumulatedUsageBeforePause
        self.trackWearBonusUsage = trackWearBonusUsage
        self.maxHeatCycles = maxHeatCycles
        self.currentHeatCycles = currentHeatCycles
        self.warningThresholdPct = warningThresholdPct
        self.isActive = isActive
    }
}

/// Pure `Sendable` snapshot of a `DocumentDeadline` for `DashboardEngine`.
struct DashboardDeadlineInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var kind: DeadlineKind
    var title: String
    var expiryDate: Date
    var counterLimit: Double?
    var isSuspended: Bool

    init(
        id: UUID = UUID(),
        kind: DeadlineKind,
        title: String,
        expiryDate: Date,
        counterLimit: Double? = nil,
        isSuspended: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.expiryDate = expiryDate
        self.counterLimit = counterLimit
        self.isSuspended = isSuspended
    }
}

/// Pure `Sendable` snapshot of a `Vehicle` and its child components, deadlines, and odometer logs.
struct DashboardVehicleInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var name: String
    var accentHexColor: String
    var usageUnit: UsageUnit
    var currentCounter: Double
    var isInSeasonalStorage: Bool
    var seasonalStorageStartedAt: Date?
    var seasonalStorageIntervals: [SeasonalStorageInterval]
    var odometerSamples: [OdometerSample]
    var components: [DashboardComponentInput]
    var deadlines: [DashboardDeadlineInput]

    init(
        id: UUID = UUID(),
        name: String,
        accentHexColor: String = "#0A84FF",
        usageUnit: UsageUnit = .kilometers,
        currentCounter: Double = 0,
        isInSeasonalStorage: Bool = false,
        seasonalStorageStartedAt: Date? = nil,
        seasonalStorageIntervals: [SeasonalStorageInterval] = [],
        odometerSamples: [OdometerSample] = [],
        components: [DashboardComponentInput] = [],
        deadlines: [DashboardDeadlineInput] = []
    ) {
        self.id = id
        self.name = name
        self.accentHexColor = accentHexColor
        self.usageUnit = usageUnit
        self.currentCounter = currentCounter
        self.isInSeasonalStorage = isInSeasonalStorage
        self.seasonalStorageStartedAt = seasonalStorageStartedAt
        self.seasonalStorageIntervals = seasonalStorageIntervals
        self.odometerSamples = odometerSamples
        self.components = components
        self.deadlines = deadlines
    }
}

/// Non-fatal anti-typo warning types raised when validating a quick odometer update.
enum OdometerWarningKind: Sendable, Hashable {
    case regression(delta: Double)
    case unusuallyLargeJump(delta: Double, threshold: Double)
}

/// Validation outcome for a proposed quick odometer reading.
enum QuickOdometerValidation: Sendable, Hashable {
    case valid
    case warning(OdometerWarningKind)
    case invalidNegativeOrNonFinite
}

/// Pure-Swift domain engine driving the traffic-light dashboard prioritization, vehicle filtering,
/// anti-typo quick odometer validation, and SwiftData odometer update persistence.
enum DashboardEngine: Sendable {
    /// Evaluates components and deadlines across all vehicles (or one filtered vehicle) into sorted
    /// Overdue, Upcoming, and Healthy priority buckets.
    static func evaluate(
        vehicles: [DashboardVehicleInput],
        selectedVehicleID: UUID? = nil,
        upcomingWindowDays: Int = 30,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> DashboardSnapshot {
        let evaluatedVehicles: [DashboardVehicleInput]
        if let selectedVehicleID {
            evaluatedVehicles = vehicles.filter { $0.id == selectedVehicleID }
        } else {
            evaluatedVehicles = vehicles
        }

        let referenceDay = calendar.startOfDay(for: referenceDate)

        var overdueItems: [DashboardItem] = []
        var upcomingItems: [DashboardItem] = []
        var healthyItems: [DashboardItem] = []

        for vehicle in evaluatedVehicles {
            let storageIntervals = resolvedStorageIntervals(for: vehicle)

            for component in vehicle.components {
                guard component.isActive else { continue }

                let wearInput = WearInput(
                    currentVehicleCounter: vehicle.currentCounter,
                    lastResetCounter: component.lastResetCounter,
                    lastResetDate: component.lastResetDate,
                    triggerMode: component.triggerMode,
                    usageInterval: component.usageInterval,
                    timeIntervalMonths: component.timeIntervalMonths,
                    isPaused: component.isPaused,
                    accumulatedUsageBeforePause: component.accumulatedUsageBeforePause,
                    trackWearBonusUsage: component.trackWearBonusUsage,
                    maxHeatCycles: component.maxHeatCycles,
                    currentHeatCycles: component.currentHeatCycles,
                    warningThresholdPct: component.warningThresholdPct,
                    usageUnit: vehicle.usageUnit
                )
                let evaluation = WearEngine.evaluate(
                    wearInput,
                    referenceDate: referenceDate,
                    calendar: calendar
                )

                let projectionInput = ProjectionInput(
                    samples: vehicle.odometerSamples,
                    storageIntervals: storageIntervals,
                    remainingUsage: evaluation.remainingUsage,
                    timeDueDate: evaluation.timeDueDate,
                    isComponentPaused: component.isPaused,
                    isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
                    referenceDate: referenceDate
                )
                let projection = ProjectionEngine.project(projectionInput, calendar: calendar)

                let daysUntilProjectedDue: Int? = projection.earliestDueDate.flatMap { earliestDue in
                    calendar.dateComponents(
                        [.day],
                        from: referenceDay,
                        to: calendar.startOfDay(for: earliestDue)
                    ).day
                }

                let bucket: DashboardPriorityBucket
                if component.isPaused || evaluation.status == .paused {
                    bucket = .healthy
                } else if evaluation.status == .overdue {
                    bucket = .overdue
                } else if evaluation.status == .warning {
                    bucket = .upcoming
                } else if let daysUntilProjectedDue, daysUntilProjectedDue <= upcomingWindowDays {
                    bucket = .upcoming
                } else {
                    bucket = .healthy
                }

                let urgencyScore = componentUrgencyScore(
                    bucket: bucket,
                    isPaused: component.isPaused || evaluation.status == .paused,
                    evaluation: evaluation,
                    warningThresholdPct: component.warningThresholdPct,
                    daysUntilProjectedDue: daysUntilProjectedDue,
                    upcomingWindowDays: upcomingWindowDays
                )

                let item = DashboardItem(
                    id: "component-\(component.id.uuidString)",
                    vehicleID: vehicle.id,
                    vehicleName: vehicle.name,
                    vehicleAccentHexColor: vehicle.accentHexColor,
                    vehicleUsageUnit: vehicle.usageUnit,
                    isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
                    title: component.name,
                    bucket: bucket,
                    urgencyScore: urgencyScore,
                    kind: .component(
                        componentID: component.id,
                        category: component.category,
                        evaluation: evaluation,
                        projection: projection,
                        isPaused: component.isPaused || evaluation.status == .paused
                    )
                )

                switch bucket {
                case .overdue: overdueItems.append(item)
                case .upcoming: upcomingItems.append(item)
                case .healthy: healthyItems.append(item)
                }
            }

            for deadline in vehicle.deadlines {
                // Road tax counts to its payment deadline; every other kind to its expiry date.
                let statusDay = calendar.startOfDay(
                    for: BureaucracyEngine.statusDate(kind: deadline.kind, expiryDate: deadline.expiryDate, calendar: calendar)
                )
                let rawDaysRemaining = calendar.dateComponents(
                    [.day],
                    from: referenceDay,
                    to: statusDay
                ).day ?? 0

                if deadline.kind == .assicurazione && deadline.isSuspended {
                    let item = DashboardItem(
                        id: "deadline-\(deadline.id.uuidString)",
                        vehicleID: vehicle.id,
                        vehicleName: vehicle.name,
                        vehicleAccentHexColor: vehicle.accentHexColor,
                        vehicleUsageUnit: vehicle.usageUnit,
                        isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
                        title: deadline.title,
                        bucket: .healthy,
                        urgencyScore: -1_000.0,
                        kind: .deadline(
                            deadlineID: deadline.id,
                            kind: deadline.kind,
                            expiryDate: deadline.expiryDate,
                            daysRemaining: rawDaysRemaining,
                            isSuspended: true,
                            warrantyStatus: nil
                        )
                    )
                    healthyItems.append(item)
                    continue
                }

                if deadline.kind == .warrantyManufacturer || deadline.kind == .warrantyExtended {
                    let warrantyStatus = BureaucracyEngine.evaluateWarranty(
                        expiryDate: deadline.expiryDate,
                        counterLimit: deadline.counterLimit,
                        currentCounter: vehicle.currentCounter,
                        referenceDate: referenceDate,
                        calendar: calendar
                    )
                    guard warrantyStatus.isCovered else {
                        // Expired historical warranties stay in Deadlines & Specs without turning the dashboard red.
                        continue
                    }

                    let daysRemaining = warrantyStatus.daysRemaining ?? rawDaysRemaining
                    let bucket: DashboardPriorityBucket = daysRemaining <= upcomingWindowDays ? .upcoming : .healthy
                    let urgencyScore = deadlineUrgencyScore(
                        bucket: bucket,
                        daysRemaining: daysRemaining,
                        upcomingWindowDays: upcomingWindowDays
                    )

                    let item = DashboardItem(
                        id: "deadline-\(deadline.id.uuidString)",
                        vehicleID: vehicle.id,
                        vehicleName: vehicle.name,
                        vehicleAccentHexColor: vehicle.accentHexColor,
                        vehicleUsageUnit: vehicle.usageUnit,
                        isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
                        title: deadline.title,
                        bucket: bucket,
                        urgencyScore: urgencyScore,
                        kind: .deadline(
                            deadlineID: deadline.id,
                            kind: deadline.kind,
                            expiryDate: deadline.expiryDate,
                            daysRemaining: daysRemaining,
                            isSuspended: false,
                            warrantyStatus: warrantyStatus
                        )
                    )

                    switch bucket {
                    case .overdue: overdueItems.append(item)
                    case .upcoming: upcomingItems.append(item)
                    case .healthy: healthyItems.append(item)
                    }
                    continue
                }

                let bucket: DashboardPriorityBucket
                if rawDaysRemaining < 0 {
                    bucket = .overdue
                } else if rawDaysRemaining <= upcomingWindowDays {
                    bucket = .upcoming
                } else {
                    bucket = .healthy
                }

                let urgencyScore = deadlineUrgencyScore(
                    bucket: bucket,
                    daysRemaining: rawDaysRemaining,
                    upcomingWindowDays: upcomingWindowDays
                )

                let item = DashboardItem(
                    id: "deadline-\(deadline.id.uuidString)",
                    vehicleID: vehicle.id,
                    vehicleName: vehicle.name,
                    vehicleAccentHexColor: vehicle.accentHexColor,
                    vehicleUsageUnit: vehicle.usageUnit,
                    isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
                    title: deadline.title,
                    bucket: bucket,
                    urgencyScore: urgencyScore,
                    kind: .deadline(
                        deadlineID: deadline.id,
                        kind: deadline.kind,
                        expiryDate: deadline.expiryDate,
                        daysRemaining: rawDaysRemaining,
                        isSuspended: false,
                        warrantyStatus: nil
                    )
                )

                switch bucket {
                case .overdue: overdueItems.append(item)
                case .upcoming: upcomingItems.append(item)
                case .healthy: healthyItems.append(item)
                }
            }
        }

        return DashboardSnapshot(
            overdueItems: overdueItems.sorted(by: sortUrgencyItems),
            upcomingItems: upcomingItems.sorted(by: sortUrgencyItems),
            healthyItems: healthyItems.sorted(by: sortHealthyItems),
            vehicleCount: vehicles.count,
            filteredVehicleID: selectedVehicleID
        )
    }

    // MARK: - Quick Odometer Validation & Input Parsing

    /// Maximum single-entry forward jump before triggering an anti-typo confirmation warning.
    static func largeJumpThreshold(for unit: UsageUnit) -> Double {
        switch unit {
        case .kilometers: 50_000
        case .miles: 35_000
        case .hours: 1_000
        case .cycles: 1_000
        }
    }

    /// Validates a proposed counter reading against non-finite/negative errors, regressions, and large jumps.
    static func validateOdometerUpdate(
        currentCounter: Double,
        proposedCounter: Double,
        unit: UsageUnit
    ) -> QuickOdometerValidation {
        guard proposedCounter.isFinite, proposedCounter >= 0 else {
            return .invalidNegativeOrNonFinite
        }

        if proposedCounter < currentCounter {
            return .warning(.regression(delta: currentCounter - proposedCounter))
        }

        let threshold = largeJumpThreshold(for: unit)
        let delta = proposedCounter - currentCounter
        if delta > threshold {
            return .warning(.unusuallyLargeJump(delta: delta, threshold: threshold))
        }

        return .valid
    }

    /// Parses keypad/pasted odometer input cleanly across English and Italian decimal conventions
    /// without treating a single `.` or `,` as an ambiguous grouping separator.
    static func parseCounterInput(_ raw: String, locale: Locale = .current) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var sign = ""
        var body = trimmed
        if body.hasPrefix("-") || body.hasPrefix("+") {
            sign = String(body.removeFirst())
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !body.isEmpty else { return nil }

        let localeDecimal = locale.decimalSeparator
        if let localeDecimal,
           localeDecimal != ".",
           localeDecimal != ",",
           body.contains(localeDecimal) {
            body = body.replacingOccurrences(of: localeDecimal, with: ".")
        }

        var hasAsciiDigit = false
        var dotCount = 0
        var commaCount = 0
        for ch in body {
            if ch.isASCII && ch.isNumber {
                hasAsciiDigit = true
            } else if ch == "." {
                dotCount += 1
            } else if ch == "," {
                commaCount += 1
            } else {
                return nil
            }
        }
        guard hasAsciiDigit else { return nil }

        let normalizedBody: String
        switch (dotCount, commaCount) {
        case (0, 0):
            normalizedBody = body
        case (1, 0):
            normalizedBody = body
        case (0, 1):
            normalizedBody = body.replacingOccurrences(of: ",", with: ".")
        case (let dots, let commas) where dots >= 1 && commas >= 1:
            guard let lastDot = body.lastIndex(of: "."),
                  let lastComma = body.lastIndex(of: ",") else {
                return nil
            }
            if lastDot > lastComma && dots == 1 {
                let integerPart = String(body[..<lastDot])
                let fractionPart = String(body[body.index(after: lastDot)...])
                guard isValidGroupedInteger(integerPart, separator: ",") else { return nil }
                normalizedBody = integerPart.replacingOccurrences(of: ",", with: "") + "." + fractionPart
            } else if lastComma > lastDot && commas == 1 {
                let integerPart = String(body[..<lastComma])
                let fractionPart = String(body[body.index(after: lastComma)...])
                guard isValidGroupedInteger(integerPart, separator: ".") else { return nil }
                normalizedBody = integerPart.replacingOccurrences(of: ".", with: "") + "." + fractionPart
            } else {
                return nil
            }
        case (let dots, 0) where dots > 1:
            guard locale.groupingSeparator == ".",
                  isValidGroupedInteger(body, separator: ".") else {
                return nil
            }
            normalizedBody = body.replacingOccurrences(of: ".", with: "")
        case (0, let commas) where commas > 1:
            guard locale.groupingSeparator == ",",
                  isValidGroupedInteger(body, separator: ",") else {
                return nil
            }
            normalizedBody = body.replacingOccurrences(of: ",", with: "")
        default:
            return nil
        }

        guard let value = Double(sign + normalizedBody), value.isFinite else {
            return nil
        }
        return value
    }

    // MARK: - Internal Helpers

    private static func isValidGroupedInteger(_ text: String, separator: Character) -> Bool {
        let groups = text.split(separator: separator, omittingEmptySubsequences: false)
        guard groups.count >= 2,
              let first = groups.first,
              (1...3).contains(first.count),
              first.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return false
        }
        return groups.dropFirst().allSatisfy { group in
            group.count == 3 && group.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }

    private static func resolvedStorageIntervals(for vehicle: DashboardVehicleInput) -> [SeasonalStorageInterval] {
        var storageIntervals = vehicle.seasonalStorageIntervals
        if vehicle.isInSeasonalStorage,
           let startedAt = vehicle.seasonalStorageStartedAt {
            let hasMatchingOpenInterval = storageIntervals.contains {
                $0.endDate == nil && $0.startDate == startedAt
            }
            if !hasMatchingOpenInterval {
                storageIntervals.append(SeasonalStorageInterval(startDate: startedAt, endDate: nil))
            }
        }
        return storageIntervals
    }

    private static func componentUrgencyScore(
        bucket: DashboardPriorityBucket,
        isPaused: Bool,
        evaluation: WearEvaluation,
        warningThresholdPct: Double,
        daysUntilProjectedDue: Int?,
        upcomingWindowDays: Int
    ) -> Double {
        if isPaused {
            let safeIndex = evaluation.criticalIndex.isFinite ? evaluation.criticalIndex : 0
            return -1_000.0 + safeIndex * 100.0
        }

        let safeCriticalIndex = evaluation.criticalIndex.isFinite ? max(0.0, evaluation.criticalIndex) : 0.0
        let windowDenom = Double(max(1, upcomingWindowDays)) + 1.0

        switch bucket {
        case .overdue:
            let overdueDays = Double(max(0, -(evaluation.remainingDays ?? 0)))
            return 1_000.0 + safeCriticalIndex * 100.0 + overdueDays

        case .upcoming:
            let dateScore: Double
            if let daysUntilProjectedDue, daysUntilProjectedDue <= upcomingWindowDays {
                dateScore = 100.0 * (1.0 - Double(max(0, daysUntilProjectedDue)) / windowDenom)
            } else {
                dateScore = 0.0
            }
            if evaluation.status == .warning {
                let wearScore = min(99.9, safeCriticalIndex * 100.0)
                return max(wearScore, dateScore)
            }
            return dateScore

        case .healthy:
            let safeThreshold = max(0.01, warningThresholdPct)
            let wearRatioScore = min(99.9, (safeCriticalIndex / safeThreshold) * 100.0)
            if let daysUntilProjectedDue, daysUntilProjectedDue > 0 {
                let dateCloseness = min(99.9, 100.0 * windowDenom / (Double(daysUntilProjectedDue) + 1.0))
                return max(wearRatioScore, dateCloseness)
            }
            return wearRatioScore
        }
    }

    private static func deadlineUrgencyScore(
        bucket: DashboardPriorityBucket,
        daysRemaining: Int,
        upcomingWindowDays: Int
    ) -> Double {
        let windowDenom = Double(max(1, upcomingWindowDays)) + 1.0

        switch bucket {
        case .overdue:
            return 1_000.0 + 100.0 + Double(max(0, -daysRemaining))
        case .upcoming:
            return 100.0 * (1.0 - Double(max(0, daysRemaining)) / windowDenom)
        case .healthy:
            return min(99.9, 100.0 * windowDenom / (Double(max(0, daysRemaining)) + 1.0))
        }
    }

    private static func sortUrgencyItems(_ lhs: DashboardItem, _ rhs: DashboardItem) -> Bool {
        if lhs.urgencyScore != rhs.urgencyScore {
            return lhs.urgencyScore > rhs.urgencyScore
        }
        return sortTieBreak(lhs, rhs)
    }

    private static func sortHealthyItems(_ lhs: DashboardItem, _ rhs: DashboardItem) -> Bool {
        if lhs.isPausedOrSuspended != rhs.isPausedOrSuspended {
            return !lhs.isPausedOrSuspended
        }
        if lhs.urgencyScore != rhs.urgencyScore {
            return lhs.urgencyScore > rhs.urgencyScore
        }
        return sortTieBreak(lhs, rhs)
    }

    private static func sortTieBreak(_ lhs: DashboardItem, _ rhs: DashboardItem) -> Bool {
        let titleCompare = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
        if titleCompare != .orderedSame {
            return titleCompare == .orderedAscending
        }
        if lhs.title != rhs.title {
            return lhs.title < rhs.title
        }

        let vehicleCompare = lhs.vehicleName.localizedCaseInsensitiveCompare(rhs.vehicleName)
        if vehicleCompare != .orderedSame {
            return vehicleCompare == .orderedAscending
        }
        if lhs.vehicleName != rhs.vehicleName {
            return lhs.vehicleName < rhs.vehicleName
        }

        return lhs.id < rhs.id
    }
}

// MARK: - SwiftData @Model Adapters

extension DashboardComponentInput {
    /// Creates a `DashboardComponentInput` snapshot from a SwiftData `MaintenanceComponent` model.
    init(component: MaintenanceComponent) {
        self.init(
            id: component.id,
            name: component.name,
            category: component.category,
            triggerMode: component.triggerMode,
            usageInterval: component.usageInterval,
            timeIntervalMonths: component.timeIntervalMonths,
            lastResetCounter: component.lastResetCounter,
            lastResetDate: component.lastResetDate,
            isPaused: component.isPaused,
            accumulatedUsageBeforePause: component.accumulatedUsageBeforePause,
            trackWearBonusUsage: component.trackWearBonusUsage,
            maxHeatCycles: component.maxHeatCycles,
            currentHeatCycles: component.currentHeatCycles,
            warningThresholdPct: component.warningThresholdPct,
            isActive: component.isActive
        )
    }
}

extension DashboardDeadlineInput {
    /// Creates a `DashboardDeadlineInput` snapshot from a SwiftData `DocumentDeadline` model.
    init(deadline: DocumentDeadline) {
        self.init(
            id: deadline.id,
            kind: deadline.kind,
            title: deadline.title,
            expiryDate: deadline.expiryDate,
            counterLimit: deadline.counterLimit,
            isSuspended: deadline.isSuspended
        )
    }
}

extension DashboardVehicleInput {
    /// Creates a `DashboardVehicleInput` snapshot from a SwiftData `Vehicle` model.
    init(vehicle: Vehicle) {
        self.init(
            id: vehicle.id,
            name: vehicle.name,
            accentHexColor: vehicle.accentHexColor,
            usageUnit: vehicle.usageUnit,
            currentCounter: vehicle.currentCounter,
            isInSeasonalStorage: vehicle.isInSeasonalStorage,
            seasonalStorageStartedAt: vehicle.seasonalStorageStartedAt,
            seasonalStorageIntervals: vehicle.seasonalStorageIntervals,
            odometerSamples: vehicle.odometerLogs.map {
                OdometerSample(value: $0.value, recordedAt: $0.recordedAt)
            },
            components: vehicle.components.map(DashboardComponentInput.init(component:)),
            deadlines: vehicle.deadlines.map(DashboardDeadlineInput.init(deadline:))
        )
    }
}

extension DashboardEngine {
    /// SwiftData `@Model` adapter evaluating vehicles into prioritized traffic-light buckets.
    static func evaluate(
        vehicles: [Vehicle],
        selectedVehicleID: UUID? = nil,
        upcomingWindowDays: Int = 30,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> DashboardSnapshot {
        let totalVehicleCount = vehicles.count
        let targetVehicles: [Vehicle]
        if let selectedVehicleID {
            targetVehicles = vehicles.filter { $0.id == selectedVehicleID }
        } else {
            targetVehicles = vehicles
        }

        let snapshot = evaluate(
            vehicles: targetVehicles.map(DashboardVehicleInput.init(vehicle:)),
            selectedVehicleID: selectedVehicleID,
            upcomingWindowDays: upcomingWindowDays,
            referenceDate: referenceDate,
            calendar: calendar
        )

        return DashboardSnapshot(
            overdueItems: snapshot.overdueItems,
            upcomingItems: snapshot.upcomingItems,
            healthyItems: snapshot.healthyItems,
            vehicleCount: totalVehicleCount,
            filteredVehicleID: selectedVehicleID
        )
    }

    /// Updates `vehicle.currentCounter` and inserts a matching `OdometerLog(source: .manual)` record.
    /// Returns `nil` when `newCounter` is negative or non-finite.
    @discardableResult
    static func applyOdometerUpdate(
        vehicle: Vehicle,
        newCounter: Double,
        recordedAt: Date = .now,
        note: String? = nil,
        in modelContext: ModelContext
    ) -> OdometerLog? {
        guard newCounter.isFinite, newCounter >= 0 else {
            return nil
        }

        let trimmedNote: String? = note.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        vehicle.currentCounter = newCounter
        let log = OdometerLog(
            vehicle: vehicle,
            value: newCounter,
            recordedAt: recordedAt,
            source: .manual,
            note: trimmedNote
        )
        modelContext.insert(log)
        return log
    }
}
