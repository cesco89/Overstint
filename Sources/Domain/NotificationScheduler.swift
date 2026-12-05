import Foundation
import SwiftData
@preconcurrency import UserNotifications

/// Platform-agnostic authorization state mirrored from `UNAuthorizationStatus`.
enum NotificationAuthorizationState: String, Sendable, Equatable, Hashable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral
}

/// Scheduling priority used for deterministic tie-breaking when two notifications share a timestamp.
enum NotificationPriority: Int, Sendable, Comparable, Hashable {
    case odometerReminder = 1
    case componentWarning = 2
    case deadlineUpcoming = 3
    case componentDue = 4
    case deadlineDue = 5

    static func < (lhs: NotificationPriority, rhs: NotificationPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Pure `Sendable` descriptor of a single scheduled local notification request.
struct ScheduledNotificationDescriptor: Sendable, Hashable, Identifiable {
    var id: String { identifier }
    let identifier: String
    let title: String
    let body: String
    let triggerDate: Date
    let priority: NotificationPriority
    let categoryIdentifier: String

    init(
        identifier: String,
        title: String,
        body: String,
        triggerDate: Date,
        priority: NotificationPriority,
        categoryIdentifier: String
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.triggerDate = triggerDate
        self.priority = priority
        self.categoryIdentifier = categoryIdentifier
    }
}

/// Protocol abstracting `UNUserNotificationCenter` behind a pure `Sendable` contract for CI testability.
protocol NotificationCenterClient: Sendable {
    func authorizationStatus() async -> NotificationAuthorizationState
    func requestAuthorization() async throws -> Bool
    func pendingRequestIdentifiers() async -> [String]
    func removePendingRequests(withIdentifiers identifiers: [String]) async
    func add(_ descriptor: ScheduledNotificationDescriptor, calendar: Calendar) async throws
}

/// Production `NotificationCenterClient` delegating to `UNUserNotificationCenter.current()`.
struct UserNotificationCenterClient: NotificationCenterClient {
    init() {}

    func authorizationStatus() async -> NotificationAuthorizationState {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        case .provisional:
            return .provisional
        case .ephemeral:
            return .ephemeral
        @unknown default:
            return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    func pendingRequestIdentifiers() async -> [String] {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return requests.map { $0.identifier }
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ descriptor: ScheduledNotificationDescriptor, calendar: Calendar) async throws {
        let content = UNMutableNotificationContent()
        content.title = descriptor.title
        content.body = descriptor.body
        content.sound = .default
        content.categoryIdentifier = descriptor.categoryIdentifier

        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: descriptor.triggerDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: descriptor.identifier,
            content: content,
            trigger: trigger
        )
        try await UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Pure Sendable Scheduling Snapshots

/// Pure `Sendable` snapshot of a `DocumentDeadline` for local notification scheduling.
struct NotificationDeadlineInput: Sendable, Hashable, Identifiable {
    let id: UUID
    let kind: DeadlineKind
    let title: String
    let expiryDate: Date
    let isSuspended: Bool
    let notifyDaysBefore: [Int]

    init(
        id: UUID = UUID(),
        kind: DeadlineKind,
        title: String,
        expiryDate: Date,
        isSuspended: Bool = false,
        notifyDaysBefore: [Int] = [30, 7]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.expiryDate = expiryDate
        self.isSuspended = isSuspended
        self.notifyDaysBefore = notifyDaysBefore
    }
}

/// Pure `Sendable` snapshot of a `MaintenanceComponent` for local notification scheduling.
struct NotificationComponentInput: Sendable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let category: ComponentCategory
    let triggerMode: TriggerMode
    let usageInterval: Double?
    let timeIntervalMonths: Int?
    let lastResetCounter: Double
    let lastResetDate: Date
    let isPaused: Bool
    let accumulatedUsageBeforePause: Double
    let trackWearBonusUsage: Double
    let maxHeatCycles: Int?
    let currentHeatCycles: Int
    let warningThresholdPct: Double
    let isActive: Bool

    init(
        id: UUID = UUID(),
        name: String,
        category: ComponentCategory = .custom,
        triggerMode: TriggerMode = .bothFirstWins,
        usageInterval: Double? = nil,
        timeIntervalMonths: Int? = nil,
        lastResetCounter: Double = 0,
        lastResetDate: Date = .now,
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

/// Pure `Sendable` snapshot of a `Vehicle` and its child components, deadlines, and odometer history.
struct NotificationVehicleInput: Sendable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let currentCounter: Double
    let isInSeasonalStorage: Bool
    let seasonalStorageStartedAt: Date?
    let seasonalStorageIntervals: [SeasonalStorageInterval]
    let odometerSamples: [OdometerSample]
    let latestOdometerLogDate: Date?
    let components: [NotificationComponentInput]
    let deadlines: [NotificationDeadlineInput]

    init(
        id: UUID = UUID(),
        name: String,
        trackUsageMode: TrackUsageMode = .roadOnly,
        usageUnit: UsageUnit = .kilometers,
        currentCounter: Double = 0,
        isInSeasonalStorage: Bool = false,
        seasonalStorageStartedAt: Date? = nil,
        seasonalStorageIntervals: [SeasonalStorageInterval] = [],
        odometerSamples: [OdometerSample] = [],
        latestOdometerLogDate: Date? = nil,
        components: [NotificationComponentInput] = [],
        deadlines: [NotificationDeadlineInput] = []
    ) {
        self.id = id
        self.name = name
        self.trackUsageMode = trackUsageMode
        self.usageUnit = usageUnit
        self.currentCounter = currentCounter
        self.isInSeasonalStorage = isInSeasonalStorage
        self.seasonalStorageStartedAt = seasonalStorageStartedAt
        self.seasonalStorageIntervals = seasonalStorageIntervals
        self.odometerSamples = odometerSamples
        self.latestOdometerLogDate = latestOdometerLogDate
        self.components = components
        self.deadlines = deadlines
    }
}

/// Complete `Sendable` input batch consumed by `NotificationScheduler`.
struct NotificationScheduleInput: Sendable, Hashable {
    let vehicles: [NotificationVehicleInput]
    let preferences: NotificationPreferencesSnapshot
    let language: AppLanguage
    let referenceDate: Date
    let calendar: Calendar

    init(
        vehicles: [NotificationVehicleInput],
        preferences: NotificationPreferencesSnapshot = NotificationPreferencesSnapshot(),
        language: AppLanguage = .en,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        self.vehicles = vehicles
        self.preferences = preferences
        self.language = language
        self.referenceDate = referenceDate
        self.calendar = calendar
    }
}

// MARK: - Deterministic Notification Scheduler

/// Stateless deterministic local notification scheduler capped at 60 pending requests
/// and scoped strictly to the `overstint.alert.` identifier prefix.
enum NotificationScheduler: Sendable {
    static let identifierPrefix = "overstint.alert."
    static let maxScheduledNotifications = 60

    private static let secondsPerDay: TimeInterval = 86_400.0

    /// Builds up to 60 chronologically ordered, deterministic local notification descriptors.
    static func buildDescriptors(
        from input: NotificationScheduleInput,
        bundle: Bundle = .main
    ) -> [ScheduledNotificationDescriptor] {
        guard input.preferences.notificationsEnabled else {
            return []
        }

        let notificationHour = min(23, max(0, input.preferences.notificationHour))
        var candidates: [ScheduledNotificationDescriptor] = []

        for vehicle in input.vehicles {
            candidates.append(
                contentsOf: deadlineDescriptors(
                    for: vehicle,
                    input: input,
                    notificationHour: notificationHour,
                    bundle: bundle
                )
            )
            candidates.append(
                contentsOf: componentDescriptors(
                    for: vehicle,
                    input: input,
                    notificationHour: notificationHour,
                    bundle: bundle
                )
            )
        }

        candidates.append(
            contentsOf: odometerReminderDescriptors(
                from: input,
                notificationHour: notificationHour,
                bundle: bundle
            )
        )

        let sorted = candidates.sorted { lhs, rhs in
            if lhs.triggerDate != rhs.triggerDate {
                return lhs.triggerDate < rhs.triggerDate
            }
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            return lhs.identifier < rhs.identifier
        }

        return Array(sorted.prefix(maxScheduledNotifications))
    }

    /// Performs a prefix-scoped wipe of pending `overstint.alert.*` notifications, checks authorization,
    /// and schedules up to 60 soonest-first descriptors via `client`.
    @discardableResult
    static func reschedule(
        input: NotificationScheduleInput,
        client: any NotificationCenterClient = UserNotificationCenterClient(),
        bundle: Bundle = .main,
        requestAuthorizationIfNeeded: Bool = false
    ) async -> [ScheduledNotificationDescriptor] {
        let existingIdentifiers = await client.pendingRequestIdentifiers()
        let overstintIdentifiers = existingIdentifiers.filter { $0.hasPrefix(identifierPrefix) }
        if !overstintIdentifiers.isEmpty {
            await client.removePendingRequests(withIdentifiers: overstintIdentifiers)
        }

        guard input.preferences.notificationsEnabled else {
            return []
        }

        var status = await client.authorizationStatus()
        if status == .notDetermined && requestAuthorizationIfNeeded {
            _ = try? await client.requestAuthorization()
            status = await client.authorizationStatus()
        }

        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return []
        }

        let descriptors = buildDescriptors(from: input, bundle: bundle)
        var scheduled: [ScheduledNotificationDescriptor] = []
        scheduled.reserveCapacity(descriptors.count)

        for descriptor in descriptors {
            do {
                try await client.add(descriptor, calendar: input.calendar)
                scheduled.append(descriptor)
            } catch {
                continue
            }
        }

        return scheduled
    }

    // MARK: - Candidate Builders

    private static func deadlineDescriptors(
        for vehicle: NotificationVehicleInput,
        input: NotificationScheduleInput,
        notificationHour: Int,
        bundle: Bundle
    ) -> [ScheduledNotificationDescriptor] {
        let calendar = input.calendar
        var results: [ScheduledNotificationDescriptor] = []

        for deadline in vehicle.deadlines {
            guard !deadline.isSuspended else { continue }
            if isRoadBureaucracyDeadline(deadline.kind),
               !BureaucracyEngine.shouldGenerateRoadDeadlines(for: vehicle.trackUsageMode) {
                continue
            }

            // Road tax reminders count down to the payment deadline; other kinds to the expiry date.
            let expiryDay = calendar.startOfDay(
                for: BureaucracyEngine.statusDate(kind: deadline.kind, expiryDate: deadline.expiryDate, calendar: calendar)
            )
            let offsets = Set(deadline.notifyDaysBefore.filter { $0 >= 0 } + [0]).sorted(by: >)

            for daysBefore in offsets {
                let targetDay = calendar.date(byAdding: .day, value: -daysBefore, to: expiryDay) ?? expiryDay
                let triggerDate = normalizedTriggerDate(
                    onDayOf: targetDay,
                    hour: notificationHour,
                    calendar: calendar
                )
                guard triggerDate > input.referenceDate else { continue }

                let identifier = "\(identifierPrefix)deadline.\(deadline.id.uuidString).d\(daysBefore)"
                let title: String
                let body: String
                let priority: NotificationPriority

                if daysBefore == 0 {
                    priority = .deadlineDue
                    title = L10n.format(
                        "notification.deadline.due.title",
                        language: input.language,
                        bundle: bundle,
                        vehicle.name
                    )
                    if deadline.kind == .bollo {
                        body = L10n.format(
                            "notification.deadline.road_tax_due.body",
                            language: input.language,
                            bundle: bundle,
                            deadline.title
                        )
                    } else {
                        body = L10n.format(
                            "notification.deadline.due.body",
                            language: input.language,
                            bundle: bundle,
                            deadline.title
                        )
                    }
                } else {
                    priority = .deadlineUpcoming
                    title = L10n.format(
                        "notification.deadline.upcoming.title",
                        language: input.language,
                        bundle: bundle,
                        vehicle.name
                    )
                    if deadline.kind == .bollo {
                        body = L10n.format(
                            "notification.deadline.road_tax_upcoming.body",
                            language: input.language,
                            bundle: bundle,
                            deadline.title,
                            Int64(daysBefore)
                        )
                    } else {
                        body = L10n.format(
                            "notification.deadline.upcoming.body",
                            language: input.language,
                            bundle: bundle,
                            deadline.title,
                            Int64(daysBefore)
                        )
                    }
                }

                results.append(
                    ScheduledNotificationDescriptor(
                        identifier: identifier,
                        title: title,
                        body: body,
                        triggerDate: triggerDate,
                        priority: priority,
                        categoryIdentifier: "overstint.deadline"
                    )
                )
            }
        }

        return results
    }

    private static func componentDescriptors(
        for vehicle: NotificationVehicleInput,
        input: NotificationScheduleInput,
        notificationHour: Int,
        bundle: Bundle
    ) -> [ScheduledNotificationDescriptor] {
        guard !vehicle.isInSeasonalStorage else {
            return []
        }

        let calendar = input.calendar
        let storageIntervals = vehicle.seasonalStorageIntervals

        var results: [ScheduledNotificationDescriptor] = []

        for component in vehicle.components {
            guard component.isActive, !component.isPaused else { continue }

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
                referenceDate: input.referenceDate,
                calendar: calendar
            )

            let projectionInput = ProjectionInput(
                samples: vehicle.odometerSamples,
                storageIntervals: storageIntervals,
                remainingUsage: evaluation.remainingUsage,
                timeDueDate: evaluation.timeDueDate,
                isComponentPaused: component.isPaused,
                isVehicleInSeasonalStorage: vehicle.isInSeasonalStorage,
                referenceDate: input.referenceDate
            )
            let projection = ProjectionEngine.project(projectionInput, calendar: calendar)

            let dueTriggerDate = projection.earliestDueDate.map {
                normalizedTriggerDate(onDayOf: $0, hour: notificationHour, calendar: calendar)
            }

            let usageWarningDate = projectedUsageWarningDate(
                component: component,
                evaluation: evaluation,
                projection: projection,
                referenceDate: input.referenceDate
            )
            let timeWarningDate = projectedTimeWarningDate(
                component: component,
                evaluation: evaluation,
                referenceDate: input.referenceDate
            )

            if evaluation.status != .overdue,
               let earliestRawWarning = [usageWarningDate, timeWarningDate].compactMap({ $0 }).min() {
                let warningTriggerDate = normalizedTriggerDate(
                    onDayOf: earliestRawWarning,
                    hour: notificationHour,
                    calendar: calendar
                )
                let isStrictlyBeforeDueDay: Bool = {
                    guard let dueTriggerDate else { return true }
                    return calendar.startOfDay(for: warningTriggerDate) < calendar.startOfDay(for: dueTriggerDate)
                }()

                if warningTriggerDate > input.referenceDate && isStrictlyBeforeDueDay {
                    let thresholdPercent = max(0, min(100, Int((component.warningThresholdPct * 100).rounded())))
                    let title = L10n.format(
                        "notification.component.warning.title",
                        language: input.language,
                        bundle: bundle,
                        vehicle.name
                    )
                    let body = L10n.format(
                        "notification.component.warning.body",
                        language: input.language,
                        bundle: bundle,
                        component.name,
                        Int64(thresholdPercent)
                    )
                    results.append(
                        ScheduledNotificationDescriptor(
                            identifier: "\(identifierPrefix)component.\(component.id.uuidString).warning",
                            title: title,
                            body: body,
                            triggerDate: warningTriggerDate,
                            priority: .componentWarning,
                            categoryIdentifier: "overstint.component.warning"
                        )
                    )
                }
            }

            if let dueTriggerDate, dueTriggerDate > input.referenceDate {
                let title = L10n.format(
                    "notification.component.due.title",
                    language: input.language,
                    bundle: bundle,
                    vehicle.name
                )
                let body = L10n.format(
                    "notification.component.due.body",
                    language: input.language,
                    bundle: bundle,
                    component.name
                )
                results.append(
                    ScheduledNotificationDescriptor(
                        identifier: "\(identifierPrefix)component.\(component.id.uuidString).due",
                        title: title,
                        body: body,
                        triggerDate: dueTriggerDate,
                        priority: .componentDue,
                        categoryIdentifier: "overstint.component.due"
                    )
                )
            }
        }

        return results
    }

    private static func projectedUsageWarningDate(
        component: NotificationComponentInput,
        evaluation: WearEvaluation,
        projection: ProjectionResult,
        referenceDate: Date
    ) -> Date? {
        guard component.triggerMode != .timeOnly,
              let usageInterval = component.usageInterval,
              usageInterval > 0,
              projection.hasReliableVelocity,
              let velocity = projection.dailyVelocity,
              velocity > 0 else {
            return nil
        }

        let warningTargetUsage = usageInterval * component.warningThresholdPct
        guard evaluation.effectiveUsage < warningTargetUsage else {
            return nil
        }

        let remainingToWarning = max(0, warningTargetUsage - evaluation.effectiveUsage)
        let secondsToWarning = (remainingToWarning / velocity) * secondsPerDay
        guard secondsToWarning.isFinite else {
            return nil
        }
        return referenceDate.addingTimeInterval(secondsToWarning)
    }

    private static func projectedTimeWarningDate(
        component: NotificationComponentInput,
        evaluation: WearEvaluation,
        referenceDate: Date
    ) -> Date? {
        guard component.triggerMode != .usageOnly,
              let timeDueDate = evaluation.timeDueDate,
              let months = component.timeIntervalMonths,
              months > 0 else {
            return nil
        }

        let totalSeconds = max(secondsPerDay, timeDueDate.timeIntervalSince(component.lastResetDate))
        let candidate = component.lastResetDate.addingTimeInterval(totalSeconds * component.warningThresholdPct)
        return candidate > referenceDate ? candidate : nil
    }

    private static func odometerReminderDescriptors(
        from input: NotificationScheduleInput,
        notificationHour: Int,
        bundle: Bundle
    ) -> [ScheduledNotificationDescriptor] {
        guard input.preferences.odometerReminderEnabled else {
            return []
        }

        let activeVehicles = input.vehicles.filter { !$0.isInSeasonalStorage }
        guard !activeVehicles.isEmpty else {
            return []
        }

        let anchorDate = activeVehicles.compactMap { vehicle -> Date? in
            let latestSampleDate = vehicle.odometerSamples.map { $0.recordedAt }.max()
            switch (vehicle.latestOdometerLogDate, latestSampleDate) {
            case let (a?, b?):
                return max(a, b)
            case let (a?, nil):
                return a
            case let (nil, b?):
                return b
            case (nil, nil):
                return nil
            }
        }.max() ?? input.referenceDate

        let intervalDays = max(1, input.preferences.odometerReminderIntervalDays)
        let calendar = input.calendar
        let anchorDay = calendar.startOfDay(for: anchorDate)
        let referenceDay = calendar.startOfDay(for: input.referenceDate)
        let dayDiff = calendar.dateComponents([.day], from: anchorDay, to: referenceDay).day ?? 0
        var step = max(1, dayDiff / intervalDays)

        let title = L10n.string(
            "notification.odometer.reminder.title",
            language: input.language,
            bundle: bundle
        )
        let body = L10n.format(
            "notification.odometer.reminder.body",
            language: input.language,
            bundle: bundle,
            Int64(intervalDays)
        )

        var descriptors: [ScheduledNotificationDescriptor] = []
        descriptors.reserveCapacity(3)

        let maxIterations = step + 10_000
        while descriptors.count < 3 && step < maxIterations {
            guard let candidateDay = calendar.date(
                byAdding: .day,
                value: step * intervalDays,
                to: anchorDay
            ) else {
                break
            }

            let triggerDate = normalizedTriggerDate(
                onDayOf: candidateDay,
                hour: notificationHour,
                calendar: calendar
            )

            if triggerDate > input.referenceDate {
                let index = descriptors.count + 1
                descriptors.append(
                    ScheduledNotificationDescriptor(
                        identifier: "\(identifierPrefix)odometer.\(index)",
                        title: title,
                        body: body,
                        triggerDate: triggerDate,
                        priority: .odometerReminder,
                        categoryIdentifier: "overstint.odometer"
                    )
                )
            }
            step += 1
        }

        return descriptors
    }

    private static func normalizedTriggerDate(
        onDayOf date: Date,
        hour: Int,
        calendar: Calendar
    ) -> Date {
        let clampedHour = min(23, max(0, hour))
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = clampedHour
        components.minute = 0
        components.second = 0
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    private static func isRoadBureaucracyDeadline(_ kind: DeadlineKind) -> Bool {
        kind == .revisione || kind == .assicurazione || kind == .bollo
    }
}

// MARK: - @MainActor SwiftData Convenience Adapters

extension NotificationScheduler {
    /// Extracts a `Sendable` scheduling snapshot from `@MainActor`-isolated SwiftData `@Model` vehicles.
    @MainActor
    static func makeInput(
        from vehicles: [Vehicle],
        preferences: AppPreferences,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> NotificationScheduleInput {
        let vehicleInputs = vehicles.map { vehicle -> NotificationVehicleInput in
            let samples = vehicle.odometerLogs.map {
                OdometerSample(value: $0.value, recordedAt: $0.recordedAt)
            }
            let latestLogDate = vehicle.odometerLogs.map { $0.recordedAt }.max()
            let componentInputs = vehicle.components.map { component in
                NotificationComponentInput(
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
            let deadlineInputs = vehicle.deadlines.map { deadline in
                NotificationDeadlineInput(
                    id: deadline.id,
                    kind: deadline.kind,
                    title: deadline.title,
                    expiryDate: deadline.expiryDate,
                    isSuspended: deadline.isSuspended,
                    notifyDaysBefore: deadline.notifyDaysBefore
                )
            }
            return NotificationVehicleInput(
                id: vehicle.id,
                name: vehicle.name,
                trackUsageMode: vehicle.trackUsageMode,
                usageUnit: vehicle.usageUnit,
                currentCounter: vehicle.currentCounter,
                isInSeasonalStorage: vehicle.isInSeasonalStorage,
                seasonalStorageStartedAt: vehicle.seasonalStorageStartedAt,
                seasonalStorageIntervals: vehicle.seasonalStorageIntervals,
                odometerSamples: samples,
                latestOdometerLogDate: latestLogDate,
                components: componentInputs,
                deadlines: deadlineInputs
            )
        }

        return NotificationScheduleInput(
            vehicles: vehicleInputs,
            preferences: preferences.notificationPreferencesSnapshot,
            language: language,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Fetches all SwiftData vehicles on `@MainActor` and asynchronously reschedules notifications.
    @MainActor
    @discardableResult
    static func rescheduleAll(
        in modelContext: ModelContext,
        preferences: AppPreferences,
        language: AppLanguage,
        client: any NotificationCenterClient = UserNotificationCenterClient(),
        bundle: Bundle = .main,
        requestAuthorizationIfNeeded: Bool = false,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async -> [ScheduledNotificationDescriptor] {
        let descriptor = FetchDescriptor<Vehicle>()
        let vehicles = (try? modelContext.fetch(descriptor)) ?? []
        let input = makeInput(
            from: vehicles,
            preferences: preferences,
            language: language,
            referenceDate: referenceDate,
            calendar: calendar
        )
        return await reschedule(
            input: input,
            client: client,
            bundle: bundle,
            requestAuthorizationIfNeeded: requestAuthorizationIfNeeded
        )
    }

    /// Fire-and-forget convenience wrapper snapshotting `@MainActor` SwiftData state and rescheduling asynchronously.
    @MainActor
    static func triggerReschedule(
        in modelContext: ModelContext,
        preferences: AppPreferences? = nil,
        language: AppLanguage = L10n.activeAppLanguage()
    ) {
        let resolvedPreferences = preferences ?? AppPreferences()
        let descriptor = FetchDescriptor<Vehicle>()
        let vehicles = (try? modelContext.fetch(descriptor)) ?? []
        let input = makeInput(
            from: vehicles,
            preferences: resolvedPreferences,
            language: language
        )
        Task {
            _ = await reschedule(input: input)
        }
    }
}
