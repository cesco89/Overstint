import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("DashboardEngine")
struct DashboardEngineTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day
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

    @Test("Prioritizes components and deadlines across overdue, upcoming, and healthy buckets with deterministic ordering")
    func bucketingAndDeterministicSorting() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let resetDate = try Self.makeDate(year: 2026, month: 1, day: 1)
        let logStart = try Self.makeDate(year: 2026, month: 5, day: 2)   // 30 days prior
        let logEnd = refDate

        // Velocity = 3,000 km over 30 days = 100 km/day.
        let samples = [
            OdometerSample(value: 17_000, recordedAt: logStart),
            OdometerSample(value: 20_000, recordedAt: logEnd)
        ]

        let overdueCompHigh = DashboardComponentInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001")),
            name: "Brake Fluid",
            category: .brakeFluid,
            triggerMode: .usageOnly,
            usageInterval: 5_000,
            lastResetCounter: 13_000, // 7,000 used = 140%
            lastResetDate: resetDate
        )
        let overdueCompLow = DashboardComponentInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002")),
            name: "Air Filter",
            category: .custom,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 9_000, // 11,000 used = 110%
            lastResetDate: resetDate
        )
        let warningComp = DashboardComponentInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000003")),
            name: "Front Brake Pads",
            category: .brakePadsFront,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 11_000, // 9,000 used = 90%, remaining 1,000 km -> ETA 10 days (85% warning)
            lastResetDate: resetDate
        )
        let projectedUpcomingComp = DashboardComponentInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000004")),
            name: "Engine Oil",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 1_500,
            lastResetCounter: 19_000, // 1,000 used = 66.7% (< 85% warning), remaining 500 km -> ETA 5 days
            lastResetDate: resetDate
        )
        let healthyCloserComp = DashboardComponentInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000005")),
            name: "Spark Plugs",
            category: .sparkPlugs,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 14_000, // 6,000 used = 60%, 4,000 remaining @ 100/day = ETA 40 days (> 30d window)
            lastResetDate: resetDate
        )

        let healthyFarComp = DashboardComponentInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000006")),
            name: "Timing Belt",
            category: .timingBelt,
            triggerMode: .usageOnly,
            usageInterval: 50_000,
            lastResetCounter: 15_000, // 5,000 used = 10%, ETA 450 days
            lastResetDate: resetDate
        )

        let overdueDeadlineFar = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000010")),
            kind: .revisione,
            title: "Inspection",
            expiryDate: try Self.makeDate(year: 2026, month: 5, day: 12) // -20 days
        )
        let overdueDeadlineRecent = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000011")),
            kind: .bollo,
            title: "Road Tax",
            expiryDate: try Self.makeDate(year: 2026, month: 4, day: 30) // due April, payable until 31 May: -1 day
        )
        let dueTodayDeadline = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000012")),
            kind: .assicurazione,
            title: "Insurance",
            expiryDate: refDate // 0 days
        )
        let upcomingDeadline25d = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000013")),
            kind: .custom,
            title: "Track Permit",
            expiryDate: try Self.makeDate(year: 2026, month: 6, day: 26) // +25 days
        )
        let healthyDeadline45d = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000014")),
            kind: .custom,
            title: "Garage Lease",
            expiryDate: try Self.makeDate(year: 2026, month: 7, day: 16) // +45 days
        )
        let healthyDeadline120d = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000015")),
            kind: .custom,
            title: "Club Membership",
            expiryDate: try Self.makeDate(year: 2026, month: 9, day: 29) // +120 days
        )

        let vehicle = DashboardVehicleInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000100")),
            name: "Daily Coupe",
            usageUnit: .kilometers,
            currentCounter: 20_000,
            odometerSamples: samples,
            components: [
                overdueCompLow,
                overdueCompHigh,
                projectedUpcomingComp,
                warningComp,
                healthyFarComp,
                healthyCloserComp
            ],
            deadlines: [
                overdueDeadlineRecent,
                overdueDeadlineFar,
                upcomingDeadline25d,
                dueTodayDeadline,
                healthyDeadline120d,
                healthyDeadline45d
            ]
        )

        let snapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            upcomingWindowDays: 30,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(snapshot.vehicleCount == 1)
        #expect(snapshot.filteredVehicleID == nil)

        // Overdue bucket: 140% brake fluid & -20d inspection beat 110% air filter & -3d road tax
        let overdueTitles = snapshot.overdueItems.map(\.title)
        #expect(overdueTitles.count == 4)
        let brakeFluidIndex = try #require(overdueTitles.firstIndex(of: "Brake Fluid"))
        let airFilterIndex = try #require(overdueTitles.firstIndex(of: "Air Filter"))
        let inspectionIndex = try #require(overdueTitles.firstIndex(of: "Inspection"))
        let roadTaxIndex = try #require(overdueTitles.firstIndex(of: "Road Tax"))
        #expect(brakeFluidIndex < airFilterIndex)
        #expect(inspectionIndex < roadTaxIndex)

        // Upcoming bucket: Insurance (0d, 100.0) -> Front Brake Pads (90% warning, 90.0) -> Engine Oil (ETA 5d, 83.87) -> Track Permit (25d, 19.35)
        #expect(snapshot.upcomingItems.map(\.title) == [
            "Insurance",
            "Front Brake Pads",
            "Engine Oil",
            "Track Permit"
        ])

        // Healthy bucket: closer items precede farther ones
        let healthyTitles = snapshot.healthyItems.map(\.title)
        #expect(healthyTitles.count == 4)
        let sparkPlugsIndex = try #require(healthyTitles.firstIndex(of: "Spark Plugs"))
        let timingBeltIndex = try #require(healthyTitles.firstIndex(of: "Timing Belt"))
        let garageLeaseIndex = try #require(healthyTitles.firstIndex(of: "Garage Lease"))
        let clubMembershipIndex = try #require(healthyTitles.firstIndex(of: "Club Membership"))
        #expect(sparkPlugsIndex < timingBeltIndex)
        #expect(garageLeaseIndex < clubMembershipIndex)
    }

    @Test("Tie-breaking within a bucket is strictly deterministic by title, vehicleName, then id")
    func deterministicTieBreakOrdering() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let expiry = try Self.makeDate(year: 2026, month: 6, day: 11) // 10 days -> identical urgencyScore

        let vehicleBeta = DashboardVehicleInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000020")),
            name: "Beta Bike",
            deadlines: [
                DashboardDeadlineInput(
                    id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002")),
                    kind: .custom,
                    title: "Alpha",
                    expiryDate: expiry
                )
            ]
        )
        let vehicleAlpha = DashboardVehicleInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000021")),
            name: "Alpha Car",
            deadlines: [
                DashboardDeadlineInput(
                    id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000003")),
                    kind: .custom,
                    title: "Zulu",
                    expiryDate: expiry
                ),
                DashboardDeadlineInput(
                    id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001")),
                    kind: .custom,
                    title: "Alpha",
                    expiryDate: expiry
                )
            ]
        )

        let snapshot = DashboardEngine.evaluate(
            vehicles: [vehicleBeta, vehicleAlpha],
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(snapshot.upcomingItems.map { "\($0.title)|\($0.vehicleName)" } == [
            "Alpha|Alpha Car",
            "Alpha|Beta Bike",
            "Zulu|Alpha Car"
        ])
    }

    @Test("Excludes inactive components and isolates paused components and suspended insurance into trailing healthy items")
    func inactivePausedAndSuspendedExclusions() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let resetDate = try Self.makeDate(year: 2025, month: 1, day: 1)
        let pastDate = try Self.makeDate(year: 2026, month: 5, day: 1)

        let inactiveComponent = DashboardComponentInput(
            name: "Archived Rotor",
            category: .custom,
            triggerMode: .usageOnly,
            usageInterval: 5_000,
            lastResetCounter: 0,
            lastResetDate: resetDate,
            isActive: false
        )
        let pausedOverLimitComponent = DashboardComponentInput(
            name: "Winter Tire Set",
            category: .tireSetWinter,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 10_000,
            lastResetDate: resetDate,
            isPaused: true,
            accumulatedUsageBeforePause: 12_000 // > 100%, yet paused
        )
        let activeHealthyComponent = DashboardComponentInput(
            name: "Chain Drive",
            category: .chainDrive,
            triggerMode: .usageOnly,
            usageInterval: 20_000,
            lastResetCounter: 19_000, // 1,000 / 20,000 = 5%
            lastResetDate: resetDate
        )
        let suspendedExpiredInsurance = DashboardDeadlineInput(
            kind: .assicurazione,
            title: "Policy 2026",
            expiryDate: pastDate, // expired date, but suspended!
            isSuspended: true
        )

        let vehicle = DashboardVehicleInput(
            name: "Track Moto",
            currentCounter: 20_000,
            components: [pausedOverLimitComponent, inactiveComponent, activeHealthyComponent],
            deadlines: [suspendedExpiredInsurance]
        )

        let snapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(snapshot.overdueItems.isEmpty)
        #expect(snapshot.upcomingItems.isEmpty)
        #expect(!snapshot.healthyItems.contains { $0.title == "Archived Rotor" })
        #expect(snapshot.healthyItems.count == 3)
        #expect(snapshot.healthyItems.first?.title == "Chain Drive")
        #expect(snapshot.healthyItems.first?.isPausedOrSuspended == false)
        let allRemainingPaused = snapshot.healthyItems.dropFirst().allSatisfy { $0.isPausedOrSuspended }
        #expect(allRemainingPaused)
    }

    @Test("Omits expired warranties from overdue alerts while surfacing covered warranties expiring within 30 days")
    func warrantyCoverageAndExpiryHandling() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)

        let expiredByDateWarranty = DashboardDeadlineInput(
            kind: .warrantyManufacturer,
            title: "Expired 2Y Warranty",
            expiryDate: try Self.makeDate(year: 2026, month: 5, day: 15),
            counterLimit: 100_000
        )
        let expiredByUsageWarranty = DashboardDeadlineInput(
            kind: .warrantyExtended,
            title: "Mileage-Capped Warranty",
            expiryDate: try Self.makeDate(year: 2028, month: 1, day: 1),
            counterLimit: 50_000
        )
        let expiringSoonWarranty = DashboardDeadlineInput(
            kind: .warrantyExtended,
            title: "Powertrain Extension",
            expiryDate: try Self.makeDate(year: 2026, month: 6, day: 16), // +15 days
            counterLimit: 100_000
        )
        let healthyWarranty = DashboardDeadlineInput(
            kind: .warrantyManufacturer,
            title: "Battery Warranty",
            expiryDate: try Self.makeDate(year: 2027, month: 6, day: 1),
            counterLimit: 160_000
        )

        let vehicle = DashboardVehicleInput(
            name: "Touring Sedan",
            currentCounter: 60_000,
            deadlines: [
                expiredByDateWarranty,
                expiredByUsageWarranty,
                expiringSoonWarranty,
                healthyWarranty
            ]
        )

        let snapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            upcomingWindowDays: 30,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(snapshot.overdueItems.isEmpty)
        #expect(snapshot.upcomingItems.map(\.title) == ["Powertrain Extension"])
        #expect(snapshot.healthyItems.map(\.title) == ["Battery Warranty"])
        if case let .deadline(_, _, _, daysRemaining, _, warrantyStatus) = snapshot.upcomingItems.first?.kind {
            #expect(daysRemaining == 15)
            #expect(warrantyStatus?.isCovered == true)
        } else {
            Issue.record("Expected warranty deadline item in upcoming bucket")
        }
    }

    @Test("Seasonal storage suppresses usage-velocity upcoming projections while preserving calendar time due items")
    func seasonalStorageSuppressesUsageProjectionWhileKeepingTimeDeadlines() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let logStart = try Self.makeDate(year: 2026, month: 5, day: 2)
        let storageStart = try Self.makeDate(year: 2026, month: 6, day: 1)
        let resetDate = try Self.makeDate(year: 2025, month: 6, day: 16) // 12m -> due Jun 16, 2026 (+15d)

        let samples = [
            OdometerSample(value: 17_000, recordedAt: logStart),
            OdometerSample(value: 20_000, recordedAt: refDate) // 100 km/day
        ]

        let usageComponent = DashboardComponentInput(
            name: "Front Tires",
            category: .tiresFront,
            triggerMode: .usageOnly,
            usageInterval: 1_000,
            lastResetCounter: 19_200, // 800 used (80% < 85%), 200 left -> ETA 2 days when active!
            lastResetDate: logStart
        )
        let timeComponent = DashboardComponentInput(
            name: "Annual Brake Flush",
            category: .brakeFluid,
            triggerMode: .timeOnly,
            timeIntervalMonths: 12,
            lastResetCounter: 15_000,
            lastResetDate: resetDate,
            warningThresholdPct: 0.99 // status stays .ok (11.5/12 = 95.8%), enters upcoming via time ETA (+15d)
        )
        let inspectionDeadline = DashboardDeadlineInput(
            kind: .revisione,
            title: "MOT Inspection",
            expiryDate: try Self.makeDate(year: 2026, month: 6, day: 13) // +12 days
        )

        let storedVehicle = DashboardVehicleInput(
            name: "Stored Roadster",
            currentCounter: 20_000,
            isInSeasonalStorage: true,
            seasonalStorageStartedAt: storageStart,
            odometerSamples: samples,
            components: [usageComponent, timeComponent],
            deadlines: [inspectionDeadline]
        )

        let storedSnapshot = DashboardEngine.evaluate(
            vehicles: [storedVehicle],
            upcomingWindowDays: 30,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(storedSnapshot.overdueItems.isEmpty)
        #expect(storedSnapshot.upcomingItems.map(\.title) == [
            "MOT Inspection",
            "Annual Brake Flush"
        ])
        #expect(storedSnapshot.healthyItems.map(\.title) == ["Front Tires"])

        // When taken out of seasonal storage, the 2-day usage ETA immediately resurfaces in .upcoming.
        var activeVehicle = storedVehicle
        activeVehicle.isInSeasonalStorage = false
        activeVehicle.seasonalStorageStartedAt = nil

        let activeSnapshot = DashboardEngine.evaluate(
            vehicles: [activeVehicle],
            upcomingWindowDays: 30,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(activeSnapshot.upcomingItems.contains { $0.title == "Front Tires" })
    }

    @Test("Filters items cleanly between all vehicles and a single selected vehicle")
    func singleAndAllVehicleFiltering() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)
        let vehicleAID = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000A1"))
        let vehicleBID = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000B2"))

        let vehicleA = DashboardVehicleInput(
            id: vehicleAID,
            name: "Alfa Giulia",
            deadlines: [
                DashboardDeadlineInput(
                    kind: .revisione,
                    title: "Alfa Inspection",
                    expiryDate: try Self.makeDate(year: 2026, month: 5, day: 25)
                )
            ]
        )
        let vehicleB = DashboardVehicleInput(
            id: vehicleBID,
            name: "Ducati Panigale",
            deadlines: [
                DashboardDeadlineInput(
                    kind: .assicurazione,
                    title: "Ducati Insurance",
                    expiryDate: try Self.makeDate(year: 2026, month: 6, day: 15)
                )
            ]
        )

        let allSnapshot = DashboardEngine.evaluate(
            vehicles: [vehicleA, vehicleB],
            selectedVehicleID: nil,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(allSnapshot.vehicleCount == 2)
        #expect(allSnapshot.filteredVehicleID == nil)
        #expect(allSnapshot.overdueItems.map(\.title) == ["Alfa Inspection"])
        #expect(allSnapshot.upcomingItems.map(\.title) == ["Ducati Insurance"])

        let filteredB = DashboardEngine.evaluate(
            vehicles: [vehicleA, vehicleB],
            selectedVehicleID: vehicleBID,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(filteredB.vehicleCount == 2)
        #expect(filteredB.filteredVehicleID == vehicleBID)
        #expect(filteredB.overdueItems.isEmpty)
        #expect(filteredB.upcomingItems.map(\.title) == ["Ducati Insurance"])
        #expect(filteredB.upcomingItems.first?.vehicleID == vehicleBID)

        let missingVehicle = DashboardEngine.evaluate(
            vehicles: [vehicleA, vehicleB],
            selectedVehicleID: UUID(),
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(missingVehicle.vehicleCount == 2)
        #expect(missingVehicle.isEmpty)
    }

    @Test("Validates odometer updates for non-finite, negative, regressions, large jumps, and parses en_US/it_IT keypad input")
    func quickOdometerValidationAndParsing() {
        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10_000,
                proposedCounter: -1,
                unit: .kilometers
            ) == .invalidNegativeOrNonFinite
        )
        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10_000,
                proposedCounter: .nan,
                unit: .kilometers
            ) == .invalidNegativeOrNonFinite
        )
        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10_000,
                proposedCounter: .infinity,
                unit: .hours
            ) == .invalidNegativeOrNonFinite
        )

        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10_000,
                proposedCounter: 9_650,
                unit: .kilometers
            ) == .warning(.regression(delta: 350))
        )

        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10_000,
                proposedCounter: 60_000,
                unit: .kilometers
            ) == .valid
        )
        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10_000,
                proposedCounter: 60_001,
                unit: .kilometers
            ) == .warning(.unusuallyLargeJump(delta: 50_001, threshold: 50_000))
        )

        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 100,
                proposedCounter: 1_100,
                unit: .hours
            ) == .valid
        )
        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 100,
                proposedCounter: 1_101,
                unit: .hours
            ) == .warning(.unusuallyLargeJump(delta: 1_001, threshold: 1_000))
        )

        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 5_000,
                proposedCounter: 40_000,
                unit: .miles
            ) == .valid
        )
        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 5_000,
                proposedCounter: 40_001,
                unit: .miles
            ) == .warning(.unusuallyLargeJump(delta: 35_001, threshold: 35_000))
        )

        #expect(
            DashboardEngine.validateOdometerUpdate(
                currentCounter: 10,
                proposedCounter: 1_011,
                unit: .cycles
            ) == .warning(.unusuallyLargeJump(delta: 1_001, threshold: 1_000))
        )

        let enUS = Locale(identifier: "en_US")
        let itIT = Locale(identifier: "it_IT")

        #expect(DashboardEngine.parseCounterInput(" 12500 ", locale: enUS) == 12_500)
        #expect(DashboardEngine.parseCounterInput("12500.5", locale: enUS) == 12_500.5)
        #expect(DashboardEngine.parseCounterInput("12500,5", locale: enUS) == 12_500.5)
        #expect(DashboardEngine.parseCounterInput("12,500", locale: enUS) == 12.5)
        #expect(DashboardEngine.parseCounterInput("12,500.25", locale: enUS) == 12_500.25)
        #expect(DashboardEngine.parseCounterInput("1,234,567", locale: enUS) == 1_234_567)

        #expect(DashboardEngine.parseCounterInput(" 12500 ", locale: itIT) == 12_500)
        #expect(DashboardEngine.parseCounterInput("12500,5", locale: itIT) == 12_500.5)
        #expect(DashboardEngine.parseCounterInput("12500.5", locale: itIT) == 12_500.5)
        #expect(DashboardEngine.parseCounterInput("12.500", locale: itIT) == 12.5)
        #expect(DashboardEngine.parseCounterInput("12.500,25", locale: itIT) == 12_500.25)
        #expect(DashboardEngine.parseCounterInput("1.234.567", locale: itIT) == 1_234_567)

        #expect(DashboardEngine.parseCounterInput("-50", locale: itIT) == -50)
        #expect(DashboardEngine.parseCounterInput("", locale: enUS) == nil)
        #expect(DashboardEngine.parseCounterInput("   ", locale: itIT) == nil)
        #expect(DashboardEngine.parseCounterInput("abc", locale: enUS) == nil)
        #expect(DashboardEngine.parseCounterInput("NaN", locale: enUS) == nil)
        #expect(DashboardEngine.parseCounterInput("inf", locale: itIT) == nil)
        #expect(DashboardEngine.parseCounterInput("12..5", locale: itIT) == nil)
        #expect(DashboardEngine.parseCounterInput("12.3.4", locale: itIT) == nil)
    }

    @MainActor
    @Test("SwiftData adapters evaluate models and persist manual OdometerLog updates including confirmed overrides")
    func swiftDataDashboardEvaluationAndOdometerUpdates() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let startDate = try Self.makeDate(year: 2026, month: 1, day: 1)
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 1)

        let vehicle = Vehicle(
            name: "Street Triple",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 10_000
        )
        context.insert(vehicle)

        let baselineLog = OdometerLog(
            vehicle: vehicle,
            value: 10_000,
            recordedAt: startDate,
            source: .manual
        )
        context.insert(baselineLog)

        let oilService = MaintenanceComponent(
            vehicle: vehicle,
            name: "Oil & Filter",
            category: .serviceTagliando,
            triggerMode: .usageOnly,
            usageInterval: 10_000,
            lastResetCounter: 10_000,
            lastResetDate: startDate
        )
        context.insert(oilService)
        try context.save()

        let initialSnapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(initialSnapshot.healthyItems.map(\.title) == ["Oil & Filter"])

        // Invalid negative input must reject without mutating vehicle or inserting a log.
        let rejectedLog = DashboardEngine.applyOdometerUpdate(
            vehicle: vehicle,
            newCounter: -5,
            recordedAt: refDate,
            in: context
        )
        #expect(rejectedLog == nil)
        #expect(vehicle.currentCounter == 10_000)

        // Normal update pushing component into warning (90%)
        let manualLog = try #require(
            DashboardEngine.applyOdometerUpdate(
                vehicle: vehicle,
                newCounter: 19_000,
                recordedAt: refDate,
                note: "  Quick home check  ",
                in: context
            )
        )
        try context.save()

        #expect(vehicle.currentCounter == 19_000)
        #expect(manualLog.source == .manual)
        #expect(manualLog.value == 19_000)
        #expect(manualLog.note == "Quick home check")
        #expect(vehicle.odometerLogs.count == 2)

        let updatedSnapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(updatedSnapshot.upcomingItems.map(\.title) == ["Oil & Filter"])

        // Confirmed regression and large jump overrides persist cleanly as manual OdometerLogs.
        let regressionDate = try Self.makeDate(year: 2026, month: 6, day: 2)
        let regressionLog = try #require(
            DashboardEngine.applyOdometerUpdate(
                vehicle: vehicle,
                newCounter: 18_500,
                recordedAt: regressionDate,
                note: "Corrected typo",
                in: context
            )
        )
        #expect(vehicle.currentCounter == 18_500)
        #expect(regressionLog.source == .manual)

        let jumpDate = try Self.makeDate(year: 2026, month: 6, day: 3)
        let jumpLog = try #require(
            DashboardEngine.applyOdometerUpdate(
                vehicle: vehicle,
                newCounter: 75_000,
                recordedAt: jumpDate,
                note: "   ",
                in: context
            )
        )
        try context.save()

        #expect(vehicle.currentCounter == 75_000)
        #expect(jumpLog.source == .manual)
        #expect(jumpLog.note == nil)

        let allLogs = try context.fetch(FetchDescriptor<OdometerLog>())
        #expect(allLogs.count == 4)

        let overdueSnapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            referenceDate: jumpDate,
            calendar: Self.utcCalendar
        )
        #expect(overdueSnapshot.overdueItems.map(\.title) == ["Oil & Filter"])
    }

    @Test("Road tax stays upcoming during its payment window and is overdue after it")
    func roadTaxPaymentWindowBuckets() throws {
        let refDate = try Self.makeDate(year: 2026, month: 12, day: 5)
        let inWindow = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000201")),
            kind: .bollo,
            title: "Road Tax In Window",
            expiryDate: try Self.makeDate(year: 2026, month: 11, day: 30) // payable until 31 Dec
        )
        let afterWindow = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000202")),
            kind: .bollo,
            title: "Road Tax Late",
            expiryDate: try Self.makeDate(year: 2026, month: 10, day: 31) // payable until 30 Nov
        )
        let inspectionSameDay = DashboardDeadlineInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000203")),
            kind: .revisione,
            title: "Inspection Same Day",
            expiryDate: try Self.makeDate(year: 2026, month: 11, day: 30)
        )
        let vehicle = DashboardVehicleInput(
            id: try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000200")),
            name: "Test Car",
            deadlines: [inWindow, afterWindow, inspectionSameDay]
        )

        let snapshot = DashboardEngine.evaluate(
            vehicles: [vehicle],
            upcomingWindowDays: 30,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )

        #expect(snapshot.upcomingItems.map(\.title) == ["Road Tax In Window"])
        #expect(Set(snapshot.overdueItems.map(\.title)) == ["Road Tax Late", "Inspection Same Day"])
        let upcoming = try #require(snapshot.upcomingItems.first)
        if case let .deadline(_, _, expiryDate, daysRemaining, _, _) = upcoming.kind {
            #expect(daysRemaining == 26)
            #expect(expiryDate == (try Self.makeDate(year: 2026, month: 11, day: 30)))
        } else {
            Issue.record("expected a deadline item")
        }
        let late = try #require(snapshot.overdueItems.first { $0.title == "Road Tax Late" })
        if case let .deadline(_, _, _, daysRemaining, _, _) = late.kind {
            #expect(daysRemaining == -5)
        } else {
            Issue.record("expected a deadline item")
        }
    }
}
