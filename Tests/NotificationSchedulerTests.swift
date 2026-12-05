import Foundation
import SwiftData
import Testing
@testable import Overstint

actor MockNotificationCenterClient: NotificationCenterClient {
    private var status: NotificationAuthorizationState
    private let requestAuthorizationResult: Bool
    private let statusAfterRequest: NotificationAuthorizationState?
    private var pendingIdentifiers: [String]

    private(set) var removedIdentifiers: [[String]] = []
    private(set) var addedDescriptors: [ScheduledNotificationDescriptor] = []
    private(set) var authorizationRequests: Int = 0

    init(
        status: NotificationAuthorizationState = .authorized,
        requestAuthorizationResult: Bool = true,
        statusAfterRequest: NotificationAuthorizationState? = nil,
        pendingIdentifiers: [String] = []
    ) {
        self.status = status
        self.requestAuthorizationResult = requestAuthorizationResult
        self.statusAfterRequest = statusAfterRequest
        self.pendingIdentifiers = pendingIdentifiers
    }

    func authorizationStatus() async -> NotificationAuthorizationState {
        status
    }

    func requestAuthorization() async throws -> Bool {
        authorizationRequests += 1
        if let statusAfterRequest {
            status = statusAfterRequest
        } else if requestAuthorizationResult {
            status = .authorized
        }
        return requestAuthorizationResult
    }

    func pendingRequestIdentifiers() async -> [String] {
        pendingIdentifiers
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) async {
        removedIdentifiers.append(identifiers)
        let removedSet = Set(identifiers)
        pendingIdentifiers.removeAll { removedSet.contains($0) }
    }

    func add(_ descriptor: ScheduledNotificationDescriptor, calendar: Calendar) async throws {
        addedDescriptors.append(descriptor)
        if !pendingIdentifiers.contains(descriptor.identifier) {
            pendingIdentifiers.append(descriptor.identifier)
        }
    }
}

@Suite("NotificationScheduler")
struct NotificationSchedulerTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 0,
        minute: Int = 0
    ) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        )
        return try #require(utcCalendar.date(from: components))
    }

    @MainActor
    private static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            Vehicle.self,
            OdometerLog.self,
            MaintenanceComponent.self,
            DocumentDeadline.self,
            ServiceLog.self,
            TrackDay.self,
            TrackSession.self,
            VehicleSetup.self,
            TrackChecklist.self,
            ChecklistItem.self,
            MediaAttachment.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @Test("Prefix-scoped wipe removes only overstint.alert.* identifiers and leaves third-party requests intact")
    func prefixScopedWipePreservesOtherIdentifiers() async throws {
        let refDate = try Self.makeDate(year: 2026, month: 5, day: 1, hour: 8)
        let expiryDate = try Self.makeDate(year: 2026, month: 5, day: 20)

        let vehicle = NotificationVehicleInput(
            name: "GR Yaris",
            deadlines: [
                NotificationDeadlineInput(
                    kind: .revisione,
                    title: "Inspection",
                    expiryDate: expiryDate,
                    notifyDaysBefore: [7]
                )
            ]
        )
        let input = NotificationScheduleInput(
            vehicles: [vehicle],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: false,
                odometerReminderIntervalDays: 30,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        let client = MockNotificationCenterClient(
            status: .authorized,
            pendingIdentifiers: [
                "thirdparty.keep.1",
                "overstint.alert.stale.1",
                "overstint.alert.stale.2",
                "system.other.reminder"
            ]
        )

        let scheduled = await NotificationScheduler.reschedule(input: input, client: client)
        let removedBatches = await client.removedIdentifiers
        let remainingPending = await client.pendingRequestIdentifiers()
        let added = await client.addedDescriptors

        #expect(removedBatches == [["overstint.alert.stale.1", "overstint.alert.stale.2"]])
        #expect(remainingPending.contains("thirdparty.keep.1"))
        #expect(remainingPending.contains("system.other.reminder"))
        #expect(!remainingPending.contains("overstint.alert.stale.1"))
        #expect(!remainingPending.contains("overstint.alert.stale.2"))
        #expect(scheduled.count == 2)
        #expect(added.count == 2)
    }

    @Test("Reschedule enforces deterministic chronological 60-notification cap and priority tie-breaking")
    func sixtyNotificationCapAndTieBreaking() async throws {
        let refDate = try Self.makeDate(year: 2026, month: 5, day: 1, hour: 8)
        let sameDayDueDate = try Self.makeDate(year: 2026, month: 5, day: 5)

        var deadlines: [NotificationDeadlineInput] = []
        for dayOffset in 1...45 {
            let expiry = try #require(
                Self.utcCalendar.date(byAdding: .day, value: dayOffset, to: refDate)
            )
            deadlines.append(
                NotificationDeadlineInput(
                    kind: .custom,
                    title: "Deadline \(dayOffset)",
                    expiryDate: expiry,
                    notifyDaysBefore: [30, 7]
                )
            )
        }

        // Add a component whose time warning lands on May 5 at 09:00 to verify tie-break against Deadline 4 due on May 5.
        let resetDate = try Self.makeDate(year: 2026, month: 4, day: 15, hour: 9)
        let component = NotificationComponentInput(
            name: "Brake Fluid",
            triggerMode: .timeOnly,
            timeIntervalMonths: 1,
            lastResetDate: resetDate,
            warningThresholdPct: 0.67
        )

        let vehicle = NotificationVehicleInput(
            name: "Track Civic",
            components: [component],
            deadlines: deadlines
        )
        let input = NotificationScheduleInput(
            vehicles: [vehicle],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: true,
                odometerReminderIntervalDays: 10,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        let client = MockNotificationCenterClient(status: .authorized)
        let scheduled = await NotificationScheduler.reschedule(input: input, client: client)
        let added = await client.addedDescriptors

        #expect(scheduled.count == NotificationScheduler.maxScheduledNotifications)
        #expect(added.count == 60)

        let isSorted = zip(scheduled, scheduled.dropFirst()).allSatisfy { lhs, rhs in
            if lhs.triggerDate != rhs.triggerDate {
                return lhs.triggerDate < rhs.triggerDate
            }
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            return lhs.identifier < rhs.identifier
        }
        #expect(isSorted)

        let allOverstint = scheduled.allSatisfy {
            $0.identifier.hasPrefix(NotificationScheduler.identifierPrefix)
        }
        #expect(allOverstint)

        // Furthest-future deadline trigger (day 45 due date = June 15) must be truncated by the 60-cap.
        let lastDeadlineID = try #require(deadlines.last?.id)
        let containsFarFutureDue = scheduled.contains {
            $0.identifier == "\(NotificationScheduler.identifierPrefix)deadline.\(lastDeadlineID.uuidString).d0"
        }
        #expect(!containsFarFutureDue)

        // Verify same-timestamp tie-breaking puts higher priority (.deadlineDue) ahead of .componentWarning.
        let mayFifthAtNine = try Self.makeDate(year: 2026, month: 5, day: 5, hour: 9)
        let deadlineFourID = deadlines[3].id
        let deadlineFourDueIndex = scheduled.firstIndex {
            $0.identifier == "\(NotificationScheduler.identifierPrefix)deadline.\(deadlineFourID.uuidString).d0"
        }
        let componentWarningIndex = scheduled.firstIndex {
            $0.identifier == "\(NotificationScheduler.identifierPrefix)component.\(component.id.uuidString).warning"
        }
        let dueIdx = try #require(deadlineFourDueIndex)
        let warnIdx = try #require(componentWarningIndex)
        #expect(scheduled[dueIdx].triggerDate == mayFifthAtNine)
        #expect(scheduled[warnIdx].triggerDate == mayFifthAtNine)
        #expect(dueIdx < warnIdx)
        _ = sameDayDueDate
    }

    @Test("Excludes paused/inactive components, suspended deadlines, trackOnly road bureaucracy, seasonal storage wear/odometer, and past dates")
    func exclusionsAndSeasonalStorage() throws {
        let refDate = try Self.makeDate(year: 2026, month: 5, day: 10, hour: 10)
        let resetDate = try Self.makeDate(year: 2026, month: 4, day: 1, hour: 9)
        let futureDeadlineDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let pastDeadlineDate = try Self.makeDate(year: 2026, month: 5, day: 10) // 09:00 <= 10:00 refDate!

        let trackOnlyVehicle = NotificationVehicleInput(
            name: "Panigale V4",
            trackUsageMode: .trackOnly,
            currentCounter: 40,
            components: [
                NotificationComponentInput(
                    name: "Paused Tires",
                    triggerMode: .timeOnly,
                    timeIntervalMonths: 3,
                    lastResetDate: resetDate,
                    isPaused: true
                ),
                NotificationComponentInput(
                    name: "Inactive Oil",
                    triggerMode: .timeOnly,
                    timeIntervalMonths: 3,
                    lastResetDate: resetDate,
                    isActive: false
                )
            ],
            deadlines: [
                NotificationDeadlineInput(
                    kind: .revisione,
                    title: "Road Inspection",
                    expiryDate: futureDeadlineDate,
                    notifyDaysBefore: [30, 7]
                ),
                NotificationDeadlineInput(
                    kind: .assicurazione,
                    title: "Road Insurance",
                    expiryDate: futureDeadlineDate,
                    notifyDaysBefore: [30, 7]
                ),
                NotificationDeadlineInput(
                    kind: .bollo,
                    title: "Road Tax",
                    expiryDate: futureDeadlineDate,
                    notifyDaysBefore: [30, 7]
                ),
                NotificationDeadlineInput(
                    kind: .warrantyManufacturer,
                    title: "Factory Track Warranty",
                    expiryDate: futureDeadlineDate,
                    notifyDaysBefore: [7]
                )
            ]
        )

        let storedVehicle = NotificationVehicleInput(
            name: "Winter Stored Roadster",
            trackUsageMode: .roadOnly,
            currentCounter: 25_000,
            isInSeasonalStorage: true,
            seasonalStorageStartedAt: resetDate,
            odometerSamples: [
                OdometerSample(value: 20_000, recordedAt: resetDate),
                OdometerSample(value: 25_000, recordedAt: refDate)
            ],
            latestOdometerLogDate: refDate,
            components: [
                NotificationComponentInput(
                    name: "Engine Oil",
                    triggerMode: .bothFirstWins,
                    usageInterval: 10_000,
                    timeIntervalMonths: 6,
                    lastResetCounter: 20_000,
                    lastResetDate: resetDate
                )
            ],
            deadlines: [
                NotificationDeadlineInput(
                    kind: .assicurazione,
                    title: "Suspended Insurance",
                    expiryDate: futureDeadlineDate,
                    isSuspended: true,
                    notifyDaysBefore: [30, 7]
                ),
                NotificationDeadlineInput(
                    kind: .bollo,
                    title: "Active Road Tax",
                    expiryDate: futureDeadlineDate,
                    isSuspended: false,
                    notifyDaysBefore: [7]
                ),
                NotificationDeadlineInput(
                    kind: .custom,
                    title: "Same-Day Past Hour",
                    expiryDate: pastDeadlineDate,
                    notifyDaysBefore: [30]
                )
            ]
        )

        let input = NotificationScheduleInput(
            vehicles: [trackOnlyVehicle, storedVehicle],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: false,
                odometerReminderIntervalDays: 30,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        let descriptors = NotificationScheduler.buildDescriptors(from: input)

        // Only trackOnly warranty (d7 + d0) and stored active road tax (d7 + d0) should schedule = 4 alerts.
        let identifiers = descriptors.map { $0.identifier }
        let warrantyID = trackOnlyVehicle.deadlines[3].id
        let activeTaxID = storedVehicle.deadlines[1].id

        #expect(descriptors.count == 4)
        #expect(identifiers.contains("\(NotificationScheduler.identifierPrefix)deadline.\(warrantyID.uuidString).d7"))
        #expect(identifiers.contains("\(NotificationScheduler.identifierPrefix)deadline.\(warrantyID.uuidString).d0"))
        #expect(identifiers.contains("\(NotificationScheduler.identifierPrefix)deadline.\(activeTaxID.uuidString).d7"))
        #expect(identifiers.contains("\(NotificationScheduler.identifierPrefix)deadline.\(activeTaxID.uuidString).d0"))

        let hasAnyComponentAlert = identifiers.contains { $0.contains(".component.") }
        let hasAnyOdometerAlert = identifiers.contains { $0.contains(".odometer.") }
        let allDatesFuture = descriptors.allSatisfy { $0.triggerDate > refDate }
        #expect(!hasAnyComponentAlert)
        #expect(!hasAnyOdometerAlert)
        #expect(allDatesFuture)

        // When every vehicle is in seasonal storage, odometer reminders are suppressed even when enabled.
        let storedOnlyInput = NotificationScheduleInput(
            vehicles: [storedVehicle],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: true,
                odometerReminderIntervalDays: 30,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        let storedOnlyDescriptors = NotificationScheduler.buildDescriptors(from: storedOnlyInput)
        let storedOnlyIdentifiers = storedOnlyDescriptors.map { $0.identifier }
        #expect(storedOnlyDescriptors.count == 2)
        #expect(!storedOnlyIdentifiers.contains { $0.contains(".component.") })
        #expect(!storedOnlyIdentifiers.contains { $0.contains(".odometer.") })
    }

    @Test("Computes projected warning and 100% due triggers chronologically for usage and time components")
    func projectedComponentWarningAndDueDates() throws {
        let day0 = try Self.makeDate(year: 2026, month: 4, day: 12, hour: 8)
        let day50 = try Self.makeDate(year: 2026, month: 6, day: 1, hour: 8)

        // Velocity = 5,000 km / 50 days = 100 km/day.
        // Effective usage = 5,000; warning target (85% of 10,000) = 8,500 -> +35 days (July 6).
        // Due target (100% of 10,000) = 10,000 -> +50 days (July 21).
        let oilComponent = NotificationComponentInput(
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 10_000,
            lastResetDate: day0,
            warningThresholdPct: 0.85
        )

        // Time-only component: reset Jan 1, +12 months = 2027-01-01 (365 days), 85% = 310.25 days = 2026-11-07.
        let jan1 = try Self.makeDate(year: 2026, month: 1, day: 1)
        let fluidComponent = NotificationComponentInput(
            name: "Coolant",
            category: .custom,
            triggerMode: .timeOnly,
            timeIntervalMonths: 12,
            lastResetDate: jan1,
            warningThresholdPct: 0.85
        )

        let vehicle = NotificationVehicleInput(
            name: "Daily Civic",
            currentCounter: 15_000,
            odometerSamples: [
                OdometerSample(value: 10_000, recordedAt: day0),
                OdometerSample(value: 15_000, recordedAt: day50)
            ],
            latestOdometerLogDate: day50,
            components: [oilComponent, fluidComponent]
        )

        let input = NotificationScheduleInput(
            vehicles: [vehicle],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: false,
                odometerReminderIntervalDays: 30,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: day50,
            calendar: Self.utcCalendar
        )

        let descriptors = NotificationScheduler.buildDescriptors(from: input)
        let oilWarning = try #require(
            descriptors.first {
                $0.identifier == "\(NotificationScheduler.identifierPrefix)component.\(oilComponent.id.uuidString).warning"
            }
        )
        let oilDue = try #require(
            descriptors.first {
                $0.identifier == "\(NotificationScheduler.identifierPrefix)component.\(oilComponent.id.uuidString).due"
            }
        )
        let fluidWarning = try #require(
            descriptors.first {
                $0.identifier == "\(NotificationScheduler.identifierPrefix)component.\(fluidComponent.id.uuidString).warning"
            }
        )
        let fluidDue = try #require(
            descriptors.first {
                $0.identifier == "\(NotificationScheduler.identifierPrefix)component.\(fluidComponent.id.uuidString).due"
            }
        )

        let expectedOilWarningDate = try Self.makeDate(year: 2026, month: 7, day: 6, hour: 9)
        let expectedOilDueDate = try Self.makeDate(year: 2026, month: 7, day: 21, hour: 9)
        let expectedFluidWarningDate = try Self.makeDate(year: 2026, month: 11, day: 7, hour: 9)
        let expectedFluidDueDate = try Self.makeDate(year: 2027, month: 1, day: 1, hour: 9)

        #expect(oilWarning.triggerDate == expectedOilWarningDate)
        #expect(oilDue.triggerDate == expectedOilDueDate)
        #expect(oilWarning.triggerDate < oilDue.triggerDate)
        #expect(oilWarning.priority == .componentWarning)
        #expect(oilDue.priority == .componentDue)

        #expect(fluidWarning.triggerDate == expectedFluidWarningDate)
        #expect(fluidDue.triggerDate == expectedFluidDueDate)
        #expect(fluidWarning.triggerDate < fluidDue.triggerDate)
    }

    @Test("Periodic odometer reminder stays anchored across passive launches and re-anchors on odometer updates")
    func odometerReminderCadenceAndReanchoring() throws {
        let anchorMay1 = try Self.makeDate(year: 2026, month: 5, day: 1, hour: 14)
        let prefsEnabled = NotificationPreferencesSnapshot(
            notificationsEnabled: true,
            odometerReminderEnabled: true,
            odometerReminderIntervalDays: 30,
            notificationHour: 9
        )

        // 1. Disabled toggle produces zero reminders.
        let disabledInput = NotificationScheduleInput(
            vehicles: [NotificationVehicleInput(name: "Car", latestOdometerLogDate: anchorMay1)],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: false,
                odometerReminderIntervalDays: 30,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: anchorMay1,
            calendar: Self.utcCalendar
        )
        let disabledDescriptors = NotificationScheduler.buildDescriptors(from: disabledInput)
        #expect(disabledDescriptors.isEmpty)

        // 2. Initial schedule at anchor May 1 -> May 31, June 30, July 30.
        let initialInput = NotificationScheduleInput(
            vehicles: [NotificationVehicleInput(name: "Car", latestOdometerLogDate: anchorMay1)],
            preferences: prefsEnabled,
            language: .en,
            referenceDate: anchorMay1,
            calendar: Self.utcCalendar
        )
        let initialDescriptors = NotificationScheduler.buildDescriptors(from: initialInput)
        let initialDates = initialDescriptors.map { $0.triggerDate }
        let expectedInitial1 = try Self.makeDate(year: 2026, month: 5, day: 31, hour: 9)
        let expectedInitial2 = try Self.makeDate(year: 2026, month: 6, day: 30, hour: 9)
        let expectedInitial3 = try Self.makeDate(year: 2026, month: 7, day: 30, hour: 9)
        #expect(initialDescriptors.count == 3)
        #expect(initialDescriptors[0].identifier == "\(NotificationScheduler.identifierPrefix)odometer.1")
        #expect(initialDates == [expectedInitial1, expectedInitial2, expectedInitial3])

        // 3. Passive app launch 5 days later (no new odometer log) keeps exact same May 31 / June 30 / July 30 dates.
        let passiveLaunchDate = try Self.makeDate(year: 2026, month: 5, day: 6, hour: 11)
        let passiveInput = NotificationScheduleInput(
            vehicles: [NotificationVehicleInput(name: "Car", latestOdometerLogDate: anchorMay1)],
            preferences: prefsEnabled,
            language: .en,
            referenceDate: passiveLaunchDate,
            calendar: Self.utcCalendar
        )
        let passiveDescriptors = NotificationScheduler.buildDescriptors(from: passiveInput)
        let passiveDates = passiveDescriptors.map { $0.triggerDate }
        #expect(passiveDates == initialDates)

        // 4. New odometer log on May 10 re-anchors cadence to June 9, July 9, August 8.
        let newOdometerDate = try Self.makeDate(year: 2026, month: 5, day: 10, hour: 16)
        let reanchoredInput = NotificationScheduleInput(
            vehicles: [NotificationVehicleInput(name: "Car", latestOdometerLogDate: newOdometerDate)],
            preferences: prefsEnabled,
            language: .en,
            referenceDate: newOdometerDate,
            calendar: Self.utcCalendar
        )
        let reanchoredDescriptors = NotificationScheduler.buildDescriptors(from: reanchoredInput)
        let reanchoredDates = reanchoredDescriptors.map { $0.triggerDate }
        let expectedReanchored1 = try Self.makeDate(year: 2026, month: 6, day: 9, hour: 9)
        let expectedReanchored2 = try Self.makeDate(year: 2026, month: 7, day: 9, hour: 9)
        let expectedReanchored3 = try Self.makeDate(year: 2026, month: 8, day: 8, hour: 9)
        #expect(reanchoredDescriptors.count == 3)
        #expect(reanchoredDates == [expectedReanchored1, expectedReanchored2, expectedReanchored3])
    }

    @Test("Master toggle off and authorization states enforce safe permission and scheduling guards")
    func masterToggleAndAuthorizationGuards() async throws {
        let refDate = try Self.makeDate(year: 2026, month: 5, day: 1, hour: 8)
        let deadline = NotificationDeadlineInput(
            kind: .revisione,
            title: "Inspection",
            expiryDate: try Self.makeDate(year: 2026, month: 5, day: 20),
            notifyDaysBefore: [7]
        )
        let vehicle = NotificationVehicleInput(name: "GR Yaris", deadlines: [deadline])

        // Master toggle disabled wipes Overstint alerts and schedules 0.
        let disabledInput = NotificationScheduleInput(
            vehicles: [vehicle],
            preferences: NotificationPreferencesSnapshot(notificationsEnabled: false),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        let disabledClient = MockNotificationCenterClient(
            status: .authorized,
            pendingIdentifiers: ["overstint.alert.old.1"]
        )
        let disabledScheduled = await NotificationScheduler.reschedule(
            input: disabledInput,
            client: disabledClient,
            requestAuthorizationIfNeeded: true
        )
        let disabledAdded = await disabledClient.addedDescriptors
        let disabledRemoved = await disabledClient.removedIdentifiers
        let disabledAuthRequests = await disabledClient.authorizationRequests
        #expect(disabledScheduled.isEmpty)
        #expect(disabledAdded.isEmpty)
        #expect(disabledRemoved == [["overstint.alert.old.1"]])
        #expect(disabledAuthRequests == 0)

        // Denied authorization schedules 0 without prompting.
        let enabledInput = NotificationScheduleInput(
            vehicles: [vehicle],
            preferences: NotificationPreferencesSnapshot(notificationsEnabled: true),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        let deniedClient = MockNotificationCenterClient(status: .denied)
        let deniedScheduled = await NotificationScheduler.reschedule(
            input: enabledInput,
            client: deniedClient,
            requestAuthorizationIfNeeded: true
        )
        let deniedAuthRequests = await deniedClient.authorizationRequests
        #expect(deniedScheduled.isEmpty)
        #expect(deniedAuthRequests == 0)

        // Not determined without requestAuthorizationIfNeeded schedules 0 without prompting.
        let passiveNotDeterminedClient = MockNotificationCenterClient(status: .notDetermined)
        let passiveScheduled = await NotificationScheduler.reschedule(
            input: enabledInput,
            client: passiveNotDeterminedClient,
            requestAuthorizationIfNeeded: false
        )
        let passiveAuthRequests = await passiveNotDeterminedClient.authorizationRequests
        #expect(passiveScheduled.isEmpty)
        #expect(passiveAuthRequests == 0)

        // Not determined with requestAuthorizationIfNeeded == true requests permission and schedules once authorized.
        let promptClient = MockNotificationCenterClient(
            status: .notDetermined,
            requestAuthorizationResult: true,
            statusAfterRequest: .authorized
        )
        let promptScheduled = await NotificationScheduler.reschedule(
            input: enabledInput,
            client: promptClient,
            requestAuthorizationIfNeeded: true
        )
        let promptAuthRequests = await promptClient.authorizationRequests
        #expect(promptAuthRequests == 1)
        #expect(promptScheduled.count == 2)
    }

    @MainActor
    @Test("SwiftData rescheduleAll produces distinct bilingual en/it notifications from AppPreferences")
    func bilingualSwiftDataRescheduleAll() async throws {
        let suiteName = "overstint.tests.\(UUID().uuidString)"
        defer {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let preferences = AppPreferences(defaultsSuiteName: suiteName)
        preferences.notificationsEnabled = true
        preferences.odometerReminderEnabled = true
        preferences.odometerReminderIntervalDays = 14
        preferences.notificationHour = 8

        let refDate = try Self.makeDate(year: 2026, month: 5, day: 1, hour: 7)
        let expiryDate = try Self.makeDate(year: 2026, month: 5, day: 20)
        let resetDate = try Self.makeDate(year: 2026, month: 4, day: 1)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "GR Yaris",
            type: .car,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 15_000
        )
        context.insert(vehicle)

        let log1 = OdometerLog(vehicle: vehicle, value: 12_000, recordedAt: resetDate)
        let log2 = OdometerLog(vehicle: vehicle, value: 15_000, recordedAt: refDate)
        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 10_000,
            lastResetDate: resetDate,
            warningThresholdPct: 0.85
        )
        let deadline = DocumentDeadline(
            vehicle: vehicle,
            kind: .revisione,
            title: "Inspection",
            expiryDate: expiryDate,
            notifyDaysBefore: [7]
        )

        context.insert(log1)
        context.insert(log2)
        context.insert(component)
        context.insert(deadline)
        try context.save()

        let enClient = MockNotificationCenterClient(status: .authorized)
        let itClient = MockNotificationCenterClient(status: .authorized)

        let enScheduled = await NotificationScheduler.rescheduleAll(
            in: context,
            preferences: preferences,
            language: .en,
            client: enClient,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        let itScheduled = await NotificationScheduler.rescheduleAll(
            in: context,
            preferences: preferences,
            language: .it,
            client: itClient,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(!enScheduled.isEmpty)
        #expect(enScheduled.count == itScheduled.count)

        let deadlineUpcomingID = "\(NotificationScheduler.identifierPrefix)deadline.\(deadline.id.uuidString).d7"
        let deadlineDueID = "\(NotificationScheduler.identifierPrefix)deadline.\(deadline.id.uuidString).d0"
        let componentWarningID = "\(NotificationScheduler.identifierPrefix)component.\(component.id.uuidString).warning"
        let componentDueID = "\(NotificationScheduler.identifierPrefix)component.\(component.id.uuidString).due"
        let odometerID = "\(NotificationScheduler.identifierPrefix)odometer.1"

        let enDeadlineUpcoming = try #require(enScheduled.first { $0.identifier == deadlineUpcomingID })
        let itDeadlineUpcoming = try #require(itScheduled.first { $0.identifier == deadlineUpcomingID })
        let enDeadlineDue = try #require(enScheduled.first { $0.identifier == deadlineDueID })
        let itDeadlineDue = try #require(itScheduled.first { $0.identifier == deadlineDueID })
        let enComponentWarning = try #require(enScheduled.first { $0.identifier == componentWarningID })
        let itComponentWarning = try #require(itScheduled.first { $0.identifier == componentWarningID })
        let enComponentDue = try #require(enScheduled.first { $0.identifier == componentDueID })
        let itComponentDue = try #require(itScheduled.first { $0.identifier == componentDueID })
        let enOdometer = try #require(enScheduled.first { $0.identifier == odometerID })
        let itOdometer = try #require(itScheduled.first { $0.identifier == odometerID })

        #expect(enDeadlineUpcoming.title != itDeadlineUpcoming.title)
        #expect(enDeadlineUpcoming.body != itDeadlineUpcoming.body)
        #expect(!enDeadlineUpcoming.title.contains("notification."))
        #expect(!itDeadlineUpcoming.title.contains("notification."))

        #expect(enDeadlineDue.title != itDeadlineDue.title)
        #expect(enDeadlineDue.body != itDeadlineDue.body)
        #expect(enDeadlineDue.title.contains("GR Yaris"))
        #expect(enDeadlineDue.body.contains("Inspection"))
        #expect(!enDeadlineDue.title.contains("notification."))
        #expect(!itDeadlineDue.title.contains("notification."))

        #expect(enComponentWarning.title != itComponentWarning.title)
        #expect(enComponentWarning.body != itComponentWarning.body)
        #expect(enComponentWarning.body.contains("Engine Oil"))

        #expect(enComponentDue.title != itComponentDue.title)
        #expect(enComponentDue.body != itComponentDue.body)
        #expect(enComponentDue.body.contains("Engine Oil"))

        #expect(enOdometer.title == "Update Odometer")
        #expect(itOdometer.title == "Aggiorna Contachilometri")
        #expect(enOdometer.body != itOdometer.body)
        #expect(Self.utcCalendar.component(.hour, from: enOdometer.triggerDate) == 8)
    }

    @MainActor
    @Test("AppPreferences synchronizes bidirectionally with OverstintFormatters and clamps notification defaults")
    func appPreferencesUserDefaultsSync() {
        let suiteName = "overstint.tests.\(UUID().uuidString)"
        defer {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let prefs = AppPreferences(defaultsSuiteName: suiteName)
        #expect(prefs.currencyCodeOverride == nil)
        #expect(prefs.pressureUnitOverride == nil)
        #expect(prefs.temperatureUnitOverride == nil)
        #expect(prefs.notificationsEnabled == true)
        #expect(prefs.odometerReminderEnabled == false)
        #expect(prefs.odometerReminderIntervalDays == 30)
        #expect(prefs.notificationHour == 9)

        let itLocale = Locale(identifier: "it_IT")
        let usLocale = Locale(identifier: "en_US")
        #expect(prefs.effectiveCurrencyCode(locale: itLocale) == "EUR")
        #expect(prefs.effectivePressureUnit(locale: itLocale) == .bar)
        #expect(prefs.effectiveTemperatureUnit(locale: itLocale) == .celsius)
        #expect(prefs.effectiveCurrencyCode(locale: usLocale) == "USD")
        #expect(prefs.effectivePressureUnit(locale: usLocale) == .psi)
        #expect(prefs.effectiveTemperatureUnit(locale: usLocale) == .fahrenheit)

        // Mutating AppPreferences updates OverstintFormatters UserDefaults keys.
        prefs.currencyCodeOverride = " usd "
        prefs.pressureUnitOverride = .psi
        prefs.temperatureUnitOverride = .fahrenheit
        #expect(prefs.currencyCodeOverride == "USD")
        #expect(OverstintFormatters.effectiveCurrencyCode(locale: itLocale, defaultsSuiteName: suiteName) == "USD")
        #expect(OverstintFormatters.effectivePressureUnit(locale: itLocale, defaultsSuiteName: suiteName) == .psi)
        #expect(OverstintFormatters.effectiveTemperatureUnit(locale: itLocale, defaultsSuiteName: suiteName) == .fahrenheit)

        // Formatting helpers match OverstintFormatters.
        let formattedCurrency = prefs.formatCurrency(123.45, locale: itLocale)
        let expectedCurrency = OverstintFormatters.currency(123.45, locale: itLocale, defaultsSuiteName: suiteName)
        let formattedPressure = prefs.formatPressure(fromBar: 2.2, locale: itLocale)
        let expectedPressure = OverstintFormatters.pressure(fromBar: 2.2, locale: itLocale, defaultsSuiteName: suiteName)
        let formattedTemperature = prefs.formatTemperature(fromCelsius: 25, locale: itLocale)
        let expectedTemperature = OverstintFormatters.temperature(fromCelsius: 25, locale: itLocale, defaultsSuiteName: suiteName)
        #expect(formattedCurrency == expectedCurrency)
        #expect(formattedPressure == expectedPressure)
        #expect(formattedTemperature == expectedTemperature)

        // Clearing overrides returns to Auto mode.
        prefs.currencyCodeOverride = nil
        prefs.pressureUnitOverride = nil
        prefs.temperatureUnitOverride = nil
        #expect(OverstintFormatters.effectiveCurrencyCode(locale: itLocale, defaultsSuiteName: suiteName) == "EUR")
        #expect(OverstintFormatters.effectivePressureUnit(locale: itLocale, defaultsSuiteName: suiteName) == .bar)
        #expect(OverstintFormatters.effectiveTemperatureUnit(locale: itLocale, defaultsSuiteName: suiteName) == .celsius)

        // External write to OverstintFormatters propagates back via reloadFromDefaults().
        OverstintFormatters.setCurrencyCodeOverride("gbp", defaultsSuiteName: suiteName)
        prefs.reloadFromDefaults()
        #expect(prefs.currencyCodeOverride == "GBP")

        // Notification clamping and snapshot persistence.
        prefs.notificationsEnabled = false
        prefs.odometerReminderEnabled = true
        prefs.odometerReminderIntervalDays = 0
        #expect(prefs.odometerReminderIntervalDays == 1)
        prefs.odometerReminderIntervalDays = 999
        #expect(prefs.odometerReminderIntervalDays == 365)
        prefs.notificationHour = -3
        #expect(prefs.notificationHour == 0)
        prefs.notificationHour = 29
        #expect(prefs.notificationHour == 23)

        let snapshot = prefs.notificationPreferencesSnapshot
        #expect(snapshot.notificationsEnabled == false)
        #expect(snapshot.odometerReminderEnabled == true)
        #expect(snapshot.odometerReminderIntervalDays == 365)
        #expect(snapshot.notificationHour == 23)

        let reloaded = AppPreferences(defaultsSuiteName: suiteName)
        #expect(reloaded.currencyCodeOverride == "GBP")
        #expect(reloaded.notificationsEnabled == false)
        #expect(reloaded.odometerReminderEnabled == true)
        #expect(reloaded.odometerReminderIntervalDays == 365)
        #expect(reloaded.notificationHour == 23)
    }

    @Test("Road tax reminders are scheduled before the payment deadline")
    func roadTaxRemindersUsePaymentDeadline() throws {
        let refDate = try Self.makeDate(year: 2026, month: 11, day: 1, hour: 8)
        let due = try Self.makeDate(year: 2026, month: 11, day: 30)
        let roadTax = NotificationDeadlineInput(kind: .bollo, title: "Road Tax", expiryDate: due, notifyDaysBefore: [30, 7])
        let inspection = NotificationDeadlineInput(kind: .revisione, title: "Inspection", expiryDate: due, notifyDaysBefore: [])
        let input = NotificationScheduleInput(
            vehicles: [NotificationVehicleInput(name: "Test Car", deadlines: [roadTax, inspection])],
            preferences: NotificationPreferencesSnapshot(
                notificationsEnabled: true,
                odometerReminderEnabled: false,
                odometerReminderIntervalDays: 30,
                notificationHour: 9
            ),
            language: .en,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        let descriptors = NotificationScheduler.buildDescriptors(from: input)
        func descriptor(_ id: UUID, _ days: Int) -> ScheduledNotificationDescriptor? {
            descriptors.first { $0.identifier == "\(NotificationScheduler.identifierPrefix)deadline.\(id.uuidString).d\(days)" }
        }

        let d30 = try #require(descriptor(roadTax.id, 30))
        let d7 = try #require(descriptor(roadTax.id, 7))
        let d0 = try #require(descriptor(roadTax.id, 0))
        #expect(d30.triggerDate == (try Self.makeDate(year: 2026, month: 12, day: 1, hour: 9)))
        #expect(d7.triggerDate == (try Self.makeDate(year: 2026, month: 12, day: 24, hour: 9)))
        #expect(d0.triggerDate == (try Self.makeDate(year: 2026, month: 12, day: 31, hour: 9)))
        #expect(d7.body == "Road Tax: 7 days left to pay.")
        #expect(d0.body == "Road Tax: today is the last day to pay.")

        let inspectionDue = try #require(descriptor(inspection.id, 0))
        #expect(inspectionDue.triggerDate == (try Self.makeDate(year: 2026, month: 11, day: 30, hour: 9)))
    }
}
