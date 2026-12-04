import Foundation
import SwiftData

/// Time window filter supported by the Spend & Analytics screen (`REQ-19`).
enum AnalyticsPeriod: String, CaseIterable, Sendable, Hashable, Identifiable {
    case threeMonths
    case sixMonths
    case oneYear
    case all

    var id: String { rawValue }

    /// Localization key in `Localizable.xcstrings` for this period chip.
    var localizationKey: String {
        switch self {
        case .threeMonths: "analytics.period.3m"
        case .sixMonths: "analytics.period.6m"
        case .oneYear: "analytics.period.1y"
        case .all: "analytics.period.all"
        }
    }

    /// Number of calendar months covered by this window, or `nil` for `.all`.
    var monthCount: Int? {
        switch self {
        case .threeMonths: 3
        case .sixMonths: 6
        case .oneYear: 12
        case .all: nil
        }
    }

    /// Inclusive start date for filtering entries up to `referenceDate`, or `nil` for `.all`.
    func startDate(relativeTo referenceDate: Date, calendar: Calendar = .current) -> Date? {
        guard let monthCount else { return nil }
        let rawStart = calendar.date(byAdding: .month, value: -monthCount, to: referenceDate) ?? referenceDate
        return calendar.startOfDay(for: rawStart)
    }
}

/// High-level ownership spend categories surfaced in Analytics charts and breakdowns.
enum AnalyticsSpendCategory: String, CaseIterable, Sendable, Hashable, Identifiable {
    case ordinary
    case unexpectedRepair
    case bureaucracy
    case trackSeason

    var id: String { rawValue }

    /// Localization key in `Localizable.xcstrings` for this spend category.
    var localizationKey: String {
        switch self {
        case .ordinary: "analytics.category.ordinary"
        case .unexpectedRepair: "analytics.category.unexpected_repair"
        case .bureaucracy: "analytics.category.bureaucracy"
        case .trackSeason: "analytics.category.track_season"
        }
    }
}

/// Single category slice for the spend breakdown donut chart and legend.
struct AnalyticsCategorySlice: Identifiable, Sendable, Hashable {
    var id: AnalyticsSpendCategory { category }
    let category: AnalyticsSpendCategory
    let amount: Double
    let percentage: Double
    let entryCount: Int

    init(
        category: AnalyticsSpendCategory,
        amount: Double,
        percentage: Double,
        entryCount: Int
    ) {
        self.category = category
        self.amount = amount
        self.percentage = percentage
        self.entryCount = entryCount
    }
}

/// Monthly stacked spend bar datum grouped by `(monthStart, category)`.
struct AnalyticsMonthlyPoint: Identifiable, Sendable, Hashable {
    let id: String
    let monthStart: Date
    let category: AnalyticsSpendCategory
    let amount: Double

    init(monthStart: Date, category: AnalyticsSpendCategory, amount: Double) {
        self.id = "\(Int64(monthStart.timeIntervalSince1970))-\(category.rawValue)"
        self.monthStart = monthStart
        self.category = category
        self.amount = amount
    }
}

/// Total spend aggregated for a single calendar month across all active categories.
struct AnalyticsMonthlyTotal: Identifiable, Sendable, Hashable {
    var id: Date { monthStart }
    let monthStart: Date
    let totalAmount: Double

    init(monthStart: Date, totalAmount: Double) {
        self.monthStart = monthStart
        self.totalAmount = totalAmount
    }
}

/// Summary KPIs calculated across the filtered vehicles and selected period.
struct AnalyticsKPIs: Sendable, Hashable {
    let totalSpend: Double
    let ordinarySpend: Double
    let unexpectedRepairSpend: Double
    let bureaucracySpend: Double
    let trackSeasonSpend: Double
    let costPerUnit: Double?
    let costPerUnitUsageDelta: Double
    let costPerUnitUnit: UsageUnit?
    let diyEstimatedSavings: Double
    let warrantyCoveredSavings: Double
    var totalEstimatedSavings: Double { diyEstimatedSavings + warrantyCoveredSavings }
    let serviceLogCount: Int
    let unexpectedRepairCount: Int
    let warrantyClaimCount: Int
    let trackDayCount: Int
    let hasTrackData: Bool

    init(
        totalSpend: Double = 0,
        ordinarySpend: Double = 0,
        unexpectedRepairSpend: Double = 0,
        bureaucracySpend: Double = 0,
        trackSeasonSpend: Double = 0,
        costPerUnit: Double? = nil,
        costPerUnitUsageDelta: Double = 0,
        costPerUnitUnit: UsageUnit? = nil,
        diyEstimatedSavings: Double = 0,
        warrantyCoveredSavings: Double = 0,
        serviceLogCount: Int = 0,
        unexpectedRepairCount: Int = 0,
        warrantyClaimCount: Int = 0,
        trackDayCount: Int = 0,
        hasTrackData: Bool = false
    ) {
        self.totalSpend = totalSpend
        self.ordinarySpend = ordinarySpend
        self.unexpectedRepairSpend = unexpectedRepairSpend
        self.bureaucracySpend = bureaucracySpend
        self.trackSeasonSpend = trackSeasonSpend
        self.costPerUnit = costPerUnit
        self.costPerUnitUsageDelta = costPerUnitUsageDelta
        self.costPerUnitUnit = costPerUnitUnit
        self.diyEstimatedSavings = diyEstimatedSavings
        self.warrantyCoveredSavings = warrantyCoveredSavings
        self.serviceLogCount = serviceLogCount
        self.unexpectedRepairCount = unexpectedRepairCount
        self.warrantyClaimCount = warrantyClaimCount
        self.trackDayCount = trackDayCount
        self.hasTrackData = hasTrackData
    }
}

/// Complete analytics snapshot consumed by Swift Charts, KPI cards, and `GarageInsightsAI`.
struct AnalyticsReport: Sendable, Hashable {
    let period: AnalyticsPeriod
    let selectedVehicleID: UUID?
    let includeTrackSeason: Bool
    let kpis: AnalyticsKPIs
    let categorySlices: [AnalyticsCategorySlice]
    let monthlySeries: [AnalyticsMonthlyPoint]
    let monthlyTotals: [AnalyticsMonthlyTotal]

    init(
        period: AnalyticsPeriod,
        selectedVehicleID: UUID?,
        includeTrackSeason: Bool,
        kpis: AnalyticsKPIs,
        categorySlices: [AnalyticsCategorySlice],
        monthlySeries: [AnalyticsMonthlyPoint],
        monthlyTotals: [AnalyticsMonthlyTotal]
    ) {
        self.period = period
        self.selectedVehicleID = selectedVehicleID
        self.includeTrackSeason = includeTrackSeason
        self.kpis = kpis
        self.categorySlices = categorySlices
        self.monthlySeries = monthlySeries
        self.monthlyTotals = monthlyTotals
    }
}

/// Pure `Sendable` snapshot of a `ServiceLog` for `AnalyticsEngine`.
struct AnalyticsServiceLogInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var category: ServiceCategory
    var date: Date
    var counterAtService: Double
    var performedBy: PerformerType
    var partsCost: Double
    var laborCost: Double
    var totalCost: Double
    var coveredValueEstimate: Double?

    init(
        id: UUID = UUID(),
        category: ServiceCategory,
        date: Date,
        counterAtService: Double = 0,
        performedBy: PerformerType = .workshop,
        partsCost: Double = 0,
        laborCost: Double = 0,
        totalCost: Double? = nil,
        coveredValueEstimate: Double? = nil
    ) {
        self.id = id
        self.category = category
        self.date = date
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.partsCost = partsCost
        self.laborCost = laborCost
        if let totalCost {
            self.totalCost = totalCost
        } else if category == .warranty {
            self.totalCost = 0
        } else {
            self.totalCost = partsCost + laborCost
        }
        self.coveredValueEstimate = coveredValueEstimate
    }
}

/// Pure `Sendable` snapshot of a `DocumentDeadline` for `AnalyticsEngine`.
struct AnalyticsDeadlineInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var kind: DeadlineKind
    var expiryDate: Date
    var recurrenceMonths: Int?
    var estimatedCost: Double?
    var isSuspended: Bool

    init(
        id: UUID = UUID(),
        kind: DeadlineKind,
        expiryDate: Date,
        recurrenceMonths: Int? = nil,
        estimatedCost: Double? = nil,
        isSuspended: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.expiryDate = expiryDate
        self.recurrenceMonths = recurrenceMonths
        self.estimatedCost = estimatedCost
        self.isSuspended = isSuspended
    }
}

/// Pure `Sendable` snapshot of a `TrackDay` for `AnalyticsEngine`.
struct AnalyticsTrackDayInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var date: Date
    var trackUsageAmount: Double
    var registrationCost: Double
    var logisticsCost: Double

    init(
        id: UUID = UUID(),
        date: Date,
        trackUsageAmount: Double = 0,
        registrationCost: Double = 0,
        logisticsCost: Double = 0
    ) {
        self.id = id
        self.date = date
        self.trackUsageAmount = trackUsageAmount
        self.registrationCost = registrationCost
        self.logisticsCost = logisticsCost
    }
}

/// Pure `Sendable` snapshot of a counter reading for usage-delta calculations.
struct AnalyticsOdometerSample: Sendable, Hashable {
    var value: Double
    var recordedAt: Date

    init(value: Double, recordedAt: Date) {
        self.value = value
        self.recordedAt = recordedAt
    }
}

/// Pure `Sendable` snapshot of a `Vehicle` and its financial/usage history.
struct AnalyticsVehicleInput: Identifiable, Sendable, Hashable {
    var id: UUID
    var name: String
    var trackUsageMode: TrackUsageMode
    var usageUnit: UsageUnit
    var currentCounter: Double
    var createdAt: Date
    var serviceLogs: [AnalyticsServiceLogInput]
    var deadlines: [AnalyticsDeadlineInput]
    var trackDays: [AnalyticsTrackDayInput]
    var odometerLogs: [AnalyticsOdometerSample]
    var overdueComponentNames: [String]
    var upcomingComponentNames: [String]

    init(
        id: UUID = UUID(),
        name: String,
        trackUsageMode: TrackUsageMode = .roadOnly,
        usageUnit: UsageUnit = .kilometers,
        currentCounter: Double = 0,
        createdAt: Date = .now,
        serviceLogs: [AnalyticsServiceLogInput] = [],
        deadlines: [AnalyticsDeadlineInput] = [],
        trackDays: [AnalyticsTrackDayInput] = [],
        odometerLogs: [AnalyticsOdometerSample] = [],
        overdueComponentNames: [String] = [],
        upcomingComponentNames: [String] = []
    ) {
        self.id = id
        self.name = name
        self.trackUsageMode = trackUsageMode
        self.usageUnit = usageUnit
        self.currentCounter = currentCounter
        self.createdAt = createdAt
        self.serviceLogs = serviceLogs
        self.deadlines = deadlines
        self.trackDays = trackDays
        self.odometerLogs = odometerLogs
        self.overdueComponentNames = overdueComponentNames
        self.upcomingComponentNames = upcomingComponentNames
    }
}

/// Pure stateless analytics engine computing period- and vehicle-filtered spend, cost/unit, and savings (`REQ-19`).
enum AnalyticsEngine: Sendable {
    private static let minimumDIYWorkshopSavings = 40.0
    private static let diyPartsLaborSavingsRatio = 0.50

    /// Evaluates analytics KPIs, category slices, and monthly series from `Sendable` vehicle snapshots.
    static func evaluate(
        vehicles: [AnalyticsVehicleInput],
        selectedVehicleID: UUID? = nil,
        period: AnalyticsPeriod = .all,
        includeTrackSeason: Bool = true,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> AnalyticsReport {
        let targetVehicles: [AnalyticsVehicleInput]
        if let selectedVehicleID {
            targetVehicles = vehicles.filter { $0.id == selectedVehicleID }
        } else {
            targetVehicles = vehicles
        }

        let periodStart = period.startDate(relativeTo: referenceDate, calendar: calendar)
        let hasTrackData = targetVehicles.contains {
            !$0.trackDays.isEmpty || $0.trackUsageMode != .roadOnly
        }

        var ordinarySpend = 0.0
        var unexpectedRepairSpend = 0.0
        var bureaucracySpend = 0.0
        var trackSeasonSpend = 0.0

        var categoryEntryCounts: [AnalyticsSpendCategory: Int] = [:]
        var monthlyBuckets: [Date: [AnalyticsSpendCategory: Double]] = [:]

        var diyEstimatedSavings = 0.0
        var warrantyCoveredSavings = 0.0
        var serviceLogCount = 0
        var unexpectedRepairCount = 0
        var warrantyClaimCount = 0
        var trackDayCount = 0

        func recordSpend(_ amount: Double, category: AnalyticsSpendCategory, date: Date) {
            guard amount > 0 else { return }
            switch category {
            case .ordinary:
                ordinarySpend += amount
            case .unexpectedRepair:
                unexpectedRepairSpend += amount
            case .bureaucracy:
                bureaucracySpend += amount
            case .trackSeason:
                trackSeasonSpend += amount
            }
            categoryEntryCounts[category, default: 0] += 1

            let monthStart = calendar.dateInterval(of: .month, for: date)?.start
                ?? calendar.startOfDay(for: date)
            monthlyBuckets[monthStart, default: [:]][category, default: 0] += amount
        }

        for vehicle in targetVehicles {
            for log in vehicle.serviceLogs {
                guard isDate(log.date, inPeriodStart: periodStart, referenceDate: referenceDate) else {
                    continue
                }
                serviceLogCount += 1
                let cost = nonNegativeFinite(log.totalCost)

                switch log.category {
                case .ordinary, .generalMaintenance:
                    recordSpend(cost, category: .ordinary, date: log.date)
                    if log.performedBy == .diy && nonNegativeFinite(log.laborCost) == 0 {
                        let parts = nonNegativeFinite(log.partsCost)
                        diyEstimatedSavings += max(minimumDIYWorkshopSavings, parts * diyPartsLaborSavingsRatio)
                    }
                case .unexpectedRepair:
                    unexpectedRepairCount += 1
                    recordSpend(cost, category: .unexpectedRepair, date: log.date)
                    if log.performedBy == .diy && nonNegativeFinite(log.laborCost) == 0 {
                        let parts = nonNegativeFinite(log.partsCost)
                        diyEstimatedSavings += max(minimumDIYWorkshopSavings, parts * diyPartsLaborSavingsRatio)
                    }
                case .warranty:
                    warrantyClaimCount += 1
                    if cost > 0 {
                        recordSpend(cost, category: .ordinary, date: log.date)
                    }
                    warrantyCoveredSavings += nonNegativeFinite(log.coveredValueEstimate ?? 0)
                }
            }

            let allowRoadDeadlines = BureaucracyEngine.shouldGenerateRoadDeadlines(for: vehicle.trackUsageMode)
            for deadline in vehicle.deadlines {
                guard let rawCost = deadline.estimatedCost else { continue }
                let cost = nonNegativeFinite(rawCost)
                guard cost > 0 else { continue }

                if isRoadDeadline(deadline.kind) && !allowRoadDeadlines {
                    continue
                }

                let anchorDate = deadlineSpendAnchorDate(
                    for: deadline,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
                guard isDate(anchorDate, inPeriodStart: periodStart, referenceDate: referenceDate) else {
                    continue
                }

                recordSpend(cost, category: .bureaucracy, date: anchorDate)
            }

            if includeTrackSeason {
                for trackDay in vehicle.trackDays {
                    guard isDate(trackDay.date, inPeriodStart: periodStart, referenceDate: referenceDate) else {
                        continue
                    }
                    trackDayCount += 1
                    let daySpend = nonNegativeFinite(trackDay.registrationCost)
                        + nonNegativeFinite(trackDay.logisticsCost)
                    recordSpend(daySpend, category: .trackSeason, date: trackDay.date)
                }
            }
        }

        let totalSpend = ordinarySpend + unexpectedRepairSpend + bureaucracySpend + trackSeasonSpend

        let costPerUnitMetrics = computeCostPerUnit(
            vehicles: targetVehicles,
            totalSpend: totalSpend,
            periodStart: periodStart,
            referenceDate: referenceDate
        )

        let kpis = AnalyticsKPIs(
            totalSpend: totalSpend,
            ordinarySpend: ordinarySpend,
            unexpectedRepairSpend: unexpectedRepairSpend,
            bureaucracySpend: bureaucracySpend,
            trackSeasonSpend: trackSeasonSpend,
            costPerUnit: costPerUnitMetrics.costPerUnit,
            costPerUnitUsageDelta: costPerUnitMetrics.usageDelta,
            costPerUnitUnit: costPerUnitMetrics.unit,
            diyEstimatedSavings: diyEstimatedSavings,
            warrantyCoveredSavings: warrantyCoveredSavings,
            serviceLogCount: serviceLogCount,
            unexpectedRepairCount: unexpectedRepairCount,
            warrantyClaimCount: warrantyClaimCount,
            trackDayCount: trackDayCount,
            hasTrackData: hasTrackData
        )

        let categorySlices = buildCategorySlices(
            totalSpend: totalSpend,
            ordinarySpend: ordinarySpend,
            unexpectedRepairSpend: unexpectedRepairSpend,
            bureaucracySpend: bureaucracySpend,
            trackSeasonSpend: trackSeasonSpend,
            entryCounts: categoryEntryCounts
        )

        let sortedMonths = monthlyBuckets.keys.sorted()
        var monthlySeries: [AnalyticsMonthlyPoint] = []
        var monthlyTotals: [AnalyticsMonthlyTotal] = []

        for monthStart in sortedMonths {
            let categoryMap = monthlyBuckets[monthStart] ?? [:]
            var monthTotal = 0.0
            for category in AnalyticsSpendCategory.allCases {
                if let amount = categoryMap[category], amount > 0 {
                    monthlySeries.append(
                        AnalyticsMonthlyPoint(monthStart: monthStart, category: category, amount: amount)
                    )
                    monthTotal += amount
                }
            }
            if monthTotal > 0 {
                monthlyTotals.append(
                    AnalyticsMonthlyTotal(monthStart: monthStart, totalAmount: monthTotal)
                )
            }
        }

        return AnalyticsReport(
            period: period,
            selectedVehicleID: selectedVehicleID,
            includeTrackSeason: includeTrackSeason,
            kpis: kpis,
            categorySlices: categorySlices,
            monthlySeries: monthlySeries,
            monthlyTotals: monthlyTotals
        )
    }

    // MARK: - Private Helpers

    private static func isDate(
        _ date: Date,
        inPeriodStart periodStart: Date?,
        referenceDate: Date
    ) -> Bool {
        guard let periodStart else {
            return true
        }
        return date >= periodStart && date <= referenceDate
    }

    private static func nonNegativeFinite(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return max(0, value)
    }

    private static func isRoadDeadline(_ kind: DeadlineKind) -> Bool {
        switch kind {
        case .revisione, .assicurazione, .bollo:
            true
        case .warrantyManufacturer, .warrantyExtended, .custom:
            false
        }
    }

    private static func deadlineSpendAnchorDate(
        for deadline: AnalyticsDeadlineInput,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date {
        if deadline.expiryDate <= referenceDate {
            return deadline.expiryDate
        }
        let monthsBack: Int? = if let recurrenceMonths = deadline.recurrenceMonths, recurrenceMonths > 0 {
            recurrenceMonths
        } else if isRoadDeadline(deadline.kind) {
            12
        } else {
            nil
        }
        if let monthsBack {
            let candidate = calendar.date(byAdding: .month, value: -monthsBack, to: deadline.expiryDate)
                ?? deadline.expiryDate
            return min(candidate, calendar.startOfDay(for: referenceDate))
        }
        return deadline.expiryDate
    }

    private static func buildCategorySlices(
        totalSpend: Double,
        ordinarySpend: Double,
        unexpectedRepairSpend: Double,
        bureaucracySpend: Double,
        trackSeasonSpend: Double,
        entryCounts: [AnalyticsSpendCategory: Int]
    ) -> [AnalyticsCategorySlice] {
        guard totalSpend > 0 else { return [] }

        let categoryAmounts: [(AnalyticsSpendCategory, Double)] = [
            (.ordinary, ordinarySpend),
            (.unexpectedRepair, unexpectedRepairSpend),
            (.bureaucracy, bureaucracySpend),
            (.trackSeason, trackSeasonSpend)
        ]

        return categoryAmounts
            .filter { $0.1 > 0 }
            .map { category, amount in
                AnalyticsCategorySlice(
                    category: category,
                    amount: amount,
                    percentage: (amount / totalSpend) * 100.0,
                    entryCount: entryCounts[category, default: 0]
                )
            }
            .sorted { lhs, rhs in
                if lhs.amount != rhs.amount {
                    return lhs.amount > rhs.amount
                }
                let lhsOrder = AnalyticsSpendCategory.allCases.firstIndex(of: lhs.category) ?? 0
                let rhsOrder = AnalyticsSpendCategory.allCases.firstIndex(of: rhs.category) ?? 0
                return lhsOrder < rhsOrder
            }
    }

    private static func computeCostPerUnit(
        vehicles: [AnalyticsVehicleInput],
        totalSpend: Double,
        periodStart: Date?,
        referenceDate: Date
    ) -> (costPerUnit: Double?, usageDelta: Double, unit: UsageUnit?) {
        guard !vehicles.isEmpty else {
            return (nil, 0, nil)
        }

        let distinctUnits = Set(vehicles.map(\.usageUnit))
        guard distinctUnits.count == 1, let sharedUnit = distinctUnits.first else {
            return (nil, 0, nil)
        }

        var totalDelta = 0.0
        for vehicle in vehicles {
            totalDelta += usageDelta(
                for: vehicle,
                periodStart: periodStart,
                referenceDate: referenceDate
            )
        }

        guard totalDelta > 0 else {
            return (nil, 0, nil)
        }

        return (totalSpend / totalDelta, totalDelta, sharedUnit)
    }

    private static func usageDelta(
        for vehicle: AnalyticsVehicleInput,
        periodStart: Date?,
        referenceDate: Date
    ) -> Double {
        var samples: [AnalyticsOdometerSample] = []
        samples.reserveCapacity(vehicle.odometerLogs.count + vehicle.serviceLogs.count)

        for sample in vehicle.odometerLogs where sample.value.isFinite && sample.value >= 0 {
            samples.append(sample)
        }
        for log in vehicle.serviceLogs where log.counterAtService.isFinite && log.counterAtService >= 0 {
            samples.append(AnalyticsOdometerSample(value: log.counterAtService, recordedAt: log.date))
        }

        samples.sort { lhs, rhs in
            if lhs.recordedAt != rhs.recordedAt {
                return lhs.recordedAt < rhs.recordedAt
            }
            return lhs.value < rhs.value
        }

        let safeCurrentCounter = vehicle.currentCounter.isFinite ? max(0, vehicle.currentCounter) : 0

        guard let periodStart else {
            // `.all` period: maxCounter - minCounter across all odometer + service logs,
            // falling back to currentCounter delta only when a single baseline log exists <= currentCounter.
            if samples.count >= 2 {
                let minCounter = samples.map(\.value).min() ?? 0
                let maxCounter = samples.map(\.value).max() ?? 0
                return max(0, maxCounter - minCounter)
            } else if let single = samples.first {
                return safeCurrentCounter > single.value ? (safeCurrentCounter - single.value) : 0
            } else {
                return 0
            }
        }

        let inWindow = samples.filter { $0.recordedAt >= periodStart && $0.recordedAt <= referenceDate }
        guard !inWindow.isEmpty else {
            return 0
        }

        let preWindowBaseline = samples.last { $0.recordedAt < periodStart }
        let windowedSamples = (preWindowBaseline.map { [$0] } ?? []) + inWindow

        if windowedSamples.count >= 2 {
            let minCounter = windowedSamples.map(\.value).min() ?? 0
            let maxCounter = windowedSamples.map(\.value).max() ?? 0
            return max(0, maxCounter - minCounter)
        } else if let single = windowedSamples.first {
            return safeCurrentCounter > single.value ? (safeCurrentCounter - single.value) : 0
        }

        return 0
    }
}

// MARK: - SwiftData @Model Adapters

extension AnalyticsServiceLogInput {
    /// Creates an `AnalyticsServiceLogInput` snapshot from a SwiftData `ServiceLog` model.
    @MainActor
    init(serviceLog: ServiceLog) {
        self.init(
            id: serviceLog.id,
            category: serviceLog.category,
            date: serviceLog.date,
            counterAtService: serviceLog.counterAtService,
            performedBy: serviceLog.performedBy,
            partsCost: serviceLog.partsCost,
            laborCost: serviceLog.laborCost,
            totalCost: serviceLog.totalCost,
            coveredValueEstimate: serviceLog.coveredValueEstimate
        )
    }
}

extension AnalyticsDeadlineInput {
    /// Creates an `AnalyticsDeadlineInput` snapshot from a SwiftData `DocumentDeadline` model.
    @MainActor
    init(deadline: DocumentDeadline) {
        self.init(
            id: deadline.id,
            kind: deadline.kind,
            expiryDate: deadline.expiryDate,
            recurrenceMonths: deadline.recurrenceMonths,
            estimatedCost: deadline.estimatedCost,
            isSuspended: deadline.isSuspended
        )
    }
}

extension AnalyticsTrackDayInput {
    /// Creates an `AnalyticsTrackDayInput` snapshot from a SwiftData `TrackDay` model.
    @MainActor
    init(trackDay: TrackDay) {
        self.init(
            id: trackDay.id,
            date: trackDay.date,
            trackUsageAmount: trackDay.trackUsageAmount,
            registrationCost: trackDay.registrationCost,
            logisticsCost: trackDay.logisticsCost
        )
    }
}

extension AnalyticsOdometerSample {
    /// Creates an `AnalyticsOdometerSample` snapshot from a SwiftData `OdometerLog` model.
    @MainActor
    init(odometerLog: OdometerLog) {
        self.init(
            value: odometerLog.value,
            recordedAt: odometerLog.recordedAt
        )
    }
}

extension AnalyticsVehicleInput {
    /// Creates an `AnalyticsVehicleInput` snapshot from a SwiftData `Vehicle` model on `@MainActor`.
    @MainActor
    init(
        vehicle: Vehicle,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        var overdueNames: [String] = []
        var upcomingNames: [String] = []

        for component in vehicle.components where component.isActive && !component.isPaused {
            let evaluation = WearEngine.evaluate(
                component: component,
                currentCounter: vehicle.currentCounter,
                usageUnit: vehicle.usageUnit,
                referenceDate: referenceDate,
                calendar: calendar
            )
            switch evaluation.status {
            case .overdue:
                overdueNames.append(component.name)
            case .warning:
                upcomingNames.append(component.name)
            case .ok, .paused:
                break
            }
        }

        self.init(
            id: vehicle.id,
            name: vehicle.name,
            trackUsageMode: vehicle.trackUsageMode,
            usageUnit: vehicle.usageUnit,
            currentCounter: vehicle.currentCounter,
            createdAt: vehicle.createdAt,
            serviceLogs: vehicle.serviceLogs.map(AnalyticsServiceLogInput.init(serviceLog:)),
            deadlines: vehicle.deadlines.map(AnalyticsDeadlineInput.init(deadline:)),
            trackDays: vehicle.trackDays.map(AnalyticsTrackDayInput.init(trackDay:)),
            odometerLogs: vehicle.odometerLogs.map(AnalyticsOdometerSample.init(odometerLog:)),
            overdueComponentNames: overdueNames,
            upcomingComponentNames: upcomingNames
        )
    }
}

extension AnalyticsEngine {
    /// SwiftData `@Model` adapter evaluating vehicles into an `AnalyticsReport` on `@MainActor`.
    @MainActor
    static func evaluate(
        vehicles: [Vehicle],
        selectedVehicleID: UUID? = nil,
        period: AnalyticsPeriod = .all,
        includeTrackSeason: Bool = true,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> AnalyticsReport {
        let snapshots = vehicles.map {
            AnalyticsVehicleInput(
                vehicle: $0,
                referenceDate: referenceDate,
                calendar: calendar
            )
        }
        return evaluate(
            vehicles: snapshots,
            selectedVehicleID: selectedVehicleID,
            period: period,
            includeTrackSeason: includeTrackSeason,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }
}
