import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("BureaucracyEngine")
struct BureaucracyEngineTests {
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

    @Test("Italian 4+2y inspection rule aligns first check and renewals to end of month including leap years")
    func italianInspectionFourPlusTwoRule() throws {
        let mayRegistration = try Self.makeDate(year: 2022, month: 5, day: 14)
        let firstMayCheck = BureaucracyEngine.firstInspectionDate(
            registrationDate: mayRegistration,
            calendar: Self.utcCalendar
        )
        #expect(firstMayCheck == (try Self.makeDate(year: 2026, month: 5, day: 31)))

        let leapRegistration = try Self.makeDate(year: 2020, month: 2, day: 29)
        let leapFirstCheck = BureaucracyEngine.firstInspectionDate(
            registrationDate: leapRegistration,
            calendar: Self.utcCalendar
        )
        #expect(leapFirstCheck == (try Self.makeDate(year: 2024, month: 2, day: 29)))

        let nonLeapFebRegistration = try Self.makeDate(year: 2021, month: 2, day: 10)
        let nonLeapFebCheck = BureaucracyEngine.firstInspectionDate(
            registrationDate: nonLeapFebRegistration,
            calendar: Self.utcCalendar
        )
        #expect(nonLeapFebCheck == (try Self.makeDate(year: 2025, month: 2, day: 28)))

        let mayRenewal = BureaucracyEngine.nextRenewalInspectionDate(
            from: firstMayCheck,
            recurrenceMonths: 24,
            calendar: Self.utcCalendar
        )
        #expect(mayRenewal == (try Self.makeDate(year: 2028, month: 5, day: 31)))

        let leapRenewal = BureaucracyEngine.nextRenewalInspectionDate(
            from: leapFirstCheck,
            recurrenceMonths: 24,
            calendar: Self.utcCalendar
        )
        #expect(leapRenewal == (try Self.makeDate(year: 2026, month: 2, day: 28)))
    }

    @Test("trackOnly profile suppresses road bureaucracy defaults while road modes emit expected drafts")
    func trackOnlySuppressesRoadBureaucracyDefaults() throws {
        let registrationDate = try Self.makeDate(year: 2022, month: 5, day: 14)
        let referenceDate = try Self.makeDate(year: 2025, month: 1, day: 10)

        #expect(!BureaucracyEngine.shouldGenerateRoadDeadlines(for: .trackOnly))
        #expect(BureaucracyEngine.shouldGenerateRoadDeadlines(for: .roadOnly))
        #expect(BureaucracyEngine.shouldGenerateRoadDeadlines(for: .mixedRoadAndTrack))

        let trackOnlyDrafts = BureaucracyEngine.defaultRoadDeadlineDrafts(
            registrationDate: registrationDate,
            trackUsageMode: .trackOnly,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar,
            includeInsurance: true,
            includeRoadTax: true
        )
        #expect(trackOnlyDrafts.isEmpty)

        let roadDrafts = BureaucracyEngine.defaultRoadDeadlineDrafts(
            registrationDate: registrationDate,
            trackUsageMode: .roadOnly,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar,
            includeInsurance: true,
            includeRoadTax: false
        )
        #expect(roadDrafts.count == 2)
        #expect(roadDrafts.first?.kind == .revisione)
        #expect(roadDrafts.first?.expiryDate == (try Self.makeDate(year: 2026, month: 5, day: 31)))
        #expect(roadDrafts.first?.recurrenceMonths == 24)
        #expect(roadDrafts.last?.kind == .assicurazione)
        #expect(roadDrafts.last?.expiryDate == (try Self.makeDate(year: 2026, month: 1, day: 10)))

        let mixedInspectionOnly = BureaucracyEngine.defaultRoadDeadlineDrafts(
            registrationDate: registrationDate,
            trackUsageMode: .mixedRoadAndTrack,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(mixedInspectionOnly.count == 1)
        #expect(mixedInspectionOnly.first?.kind == .revisione)
    }

    @Test("Road tax default keeps the latest unpaid due month instead of skipping it")
    func roadTaxDefaultKeepsLatestUnpaidDueMonth() throws {
        let referenceDate = try Self.makeDate(year: 2025, month: 1, day: 10)

        let olderRegistration = try Self.makeDate(year: 2022, month: 5, day: 14)
        let olderDrafts = BureaucracyEngine.defaultRoadDeadlineDrafts(
            registrationDate: olderRegistration,
            trackUsageMode: .roadOnly,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar,
            includeRoadTax: true
        )
        #expect(olderDrafts.last?.kind == .bollo)
        #expect(olderDrafts.last?.expiryDate == (try Self.makeDate(year: 2024, month: 5, day: 31)))
        #expect(olderDrafts.last?.recurrenceMonths == 12)

        let recentRegistration = try Self.makeDate(year: 2024, month: 6, day: 20)
        let recentRenewal = BureaucracyEngine.roadTaxSchedule(
            registrationDate: recentRegistration,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let expectedRenewal = try Self.makeDate(year: 2025, month: 6, day: 30)
        #expect(recentRenewal == .upcoming(expectedRenewal))

        let noRegistrationDrafts = BureaucracyEngine.defaultRoadDeadlineDrafts(
            registrationDate: nil,
            trackUsageMode: .roadOnly,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar,
            includeRoadTax: true
        )
        #expect(noRegistrationDrafts.count == 1)
        #expect(noRegistrationDrafts.first?.expiryDate == (try Self.makeDate(year: 2026, month: 1, day: 31)))
    }

    @MainActor
    @Test("Insurance pause is idempotent and resume extends expiry by 45 suspended days in SwiftData")
    func insurancePauseAndResume45Days() throws {
        let initialExpiry = try Self.makeDate(year: 2026, month: 10, day: 1)
        let suspendedAt = try Self.makeDate(year: 2026, month: 3, day: 1)
        let repeatPauseAt = try Self.makeDate(year: 2026, month: 3, day: 10)
        let resumeAt = try Self.makeDate(year: 2026, month: 4, day: 15)
        let expectedExtendedExpiry = try Self.makeDate(year: 2026, month: 11, day: 15)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(name: "Street Triple RS", type: .motorcycle, trackUsageMode: .mixedRoadAndTrack)
        context.insert(vehicle)

        let policy = BureaucracyEngine.makeDeadline(
            from: BureaucracyEngine.DeadlineDraft(
                kind: .assicurazione,
                title: "RCA Policy",
                expiryDate: initialExpiry,
                recurrenceMonths: 12
            ),
            vehicle: vehicle
        )
        context.insert(policy)
        try context.save()

        // Resuming an active (non-suspended) policy safely returns nil.
        let prematureResume = BureaucracyEngine.resumePolicy(
            deadline: policy,
            at: resumeAt,
            calendar: Self.utcCalendar
        )
        #expect(prematureResume == nil)

        BureaucracyEngine.pausePolicy(deadline: policy, at: suspendedAt)
        #expect(policy.isSuspended)
        #expect(policy.suspendedAt == suspendedAt)

        // Repeat pause preserves original suspendedAt timestamp.
        BureaucracyEngine.pausePolicy(deadline: policy, at: repeatPauseAt)
        #expect(policy.isSuspended)
        #expect(policy.suspendedAt == suspendedAt)

        let proposal = try #require(
            BureaucracyEngine.resumePolicy(
                deadline: policy,
                at: resumeAt,
                calendar: Self.utcCalendar
            )
        )
        try context.save()

        #expect(proposal.suspendedDays == 45)
        #expect(proposal.proposedExpiryDate == expectedExtendedExpiry)
        #expect(proposal.newTotalSuspendedDays == 45)
        #expect(!policy.isSuspended)
        #expect(policy.suspendedAt == nil)
        #expect(policy.totalSuspendedDays == 45)
        #expect(policy.expiryDate == expectedExtendedExpiry)
    }

    @Test("Insurance resume clamps negative date spans to zero suspended days")
    func insuranceResumeNegativeSpanGuard() throws {
        let currentExpiry = try Self.makeDate(year: 2026, month: 10, day: 1)
        let suspendedAt = try Self.makeDate(year: 2026, month: 4, day: 15)
        let earlierResumeDate = try Self.makeDate(year: 2026, month: 4, day: 1)

        let proposal = BureaucracyEngine.proposePolicyResume(
            currentExpiryDate: currentExpiry,
            suspendedAt: suspendedAt,
            resumeDate: earlierResumeDate,
            previousTotalSuspendedDays: 12,
            calendar: Self.utcCalendar
        )

        #expect(proposal.suspendedDays == 0)
        #expect(proposal.proposedExpiryDate == currentExpiry)
        #expect(proposal.newTotalSuspendedDays == 12)
    }

    @Test("Warranty coverage requires both valid calendar date and usage counter within limit")
    func warrantyDateAndCounterBounds() throws {
        let expiryDate = try Self.makeDate(year: 2027, month: 6, day: 30)

        let active = BureaucracyEngine.evaluateWarranty(
            expiryDate: expiryDate,
            counterLimit: 100_000,
            currentCounter: 95_000,
            referenceDate: try Self.makeDate(year: 2027, month: 6, day: 29),
            calendar: Self.utcCalendar
        )
        #expect(active.isCovered)
        #expect(!active.expiredByDate)
        #expect(!active.expiredByUsage)
        #expect(active.daysRemaining == 1)
        #expect(active.usageRemaining == 5_000)

        let exactBoundary = BureaucracyEngine.evaluateWarranty(
            expiryDate: expiryDate,
            counterLimit: 100_000,
            currentCounter: 100_000,
            referenceDate: expiryDate,
            calendar: Self.utcCalendar
        )
        #expect(exactBoundary.isCovered)
        #expect(!exactBoundary.expiredByDate)
        #expect(!exactBoundary.expiredByUsage)
        #expect(exactBoundary.daysRemaining == 0)
        #expect(exactBoundary.usageRemaining == 0)

        let expiredByDate = BureaucracyEngine.evaluateWarranty(
            expiryDate: expiryDate,
            counterLimit: 100_000,
            currentCounter: 50_000,
            referenceDate: try Self.makeDate(year: 2027, month: 7, day: 1),
            calendar: Self.utcCalendar
        )
        #expect(!expiredByDate.isCovered)
        #expect(expiredByDate.expiredByDate)
        #expect(!expiredByDate.expiredByUsage)
        #expect(expiredByDate.daysRemaining == 0)
        #expect(expiredByDate.usageRemaining == 50_000)

        let expiredByCounter = BureaucracyEngine.evaluateWarranty(
            expiryDate: expiryDate,
            counterLimit: 100_000,
            currentCounter: 100_001,
            referenceDate: try Self.makeDate(year: 2027, month: 1, day: 1),
            calendar: Self.utcCalendar
        )
        #expect(!expiredByCounter.isCovered)
        #expect(!expiredByCounter.expiredByDate)
        #expect(expiredByCounter.expiredByUsage)
        #expect((expiredByCounter.daysRemaining ?? 0) > 0)
        #expect(expiredByCounter.usageRemaining == 0)
    }

    @Test("Warranty with nil counterLimit tracks calendar expiry only")
    func unlimitedCounterWarrantyTracksDateOnly() throws {
        let expiryDate = try Self.makeDate(year: 2028, month: 1, day: 15)

        let validHighMileage = BureaucracyEngine.evaluateWarranty(
            expiryDate: expiryDate,
            counterLimit: nil,
            currentCounter: 350_000,
            referenceDate: try Self.makeDate(year: 2028, month: 1, day: 15),
            calendar: Self.utcCalendar
        )
        #expect(validHighMileage.isCovered)
        #expect(!validHighMileage.expiredByDate)
        #expect(!validHighMileage.expiredByUsage)
        #expect(validHighMileage.usageRemaining == nil)

        let expiredHighMileage = BureaucracyEngine.evaluateWarranty(
            expiryDate: expiryDate,
            counterLimit: nil,
            currentCounter: 350_000,
            referenceDate: try Self.makeDate(year: 2028, month: 1, day: 16),
            calendar: Self.utcCalendar
        )
        #expect(!expiredHighMileage.isCovered)
        #expect(expiredHighMileage.expiredByDate)
        #expect(!expiredHighMileage.expiredByUsage)
        #expect(expiredHighMileage.usageRemaining == nil)
    }

    @MainActor
    @Test("hasActiveWarranty ignores non-warranty deadlines and checks manufacturer/extended warranties")
    func hasActiveWarrantyFilteringAndSwiftDataAdapter() throws {
        let refDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let futureDate = try Self.makeDate(year: 2028, month: 6, day: 15)
        let pastDate = try Self.makeDate(year: 2025, month: 6, day: 15)

        let nonWarrantySnapshots = [
            BureaucracyEngine.WarrantySnapshot(kind: .revisione, expiryDate: futureDate, counterLimit: nil),
            BureaucracyEngine.WarrantySnapshot(kind: .assicurazione, expiryDate: futureDate, counterLimit: nil),
            BureaucracyEngine.WarrantySnapshot(kind: .bollo, expiryDate: futureDate, counterLimit: nil),
            BureaucracyEngine.WarrantySnapshot(kind: .custom, expiryDate: futureDate, counterLimit: nil)
        ]
        #expect(
            !BureaucracyEngine.hasActiveWarranty(
                snapshots: nonWarrantySnapshots,
                currentCounter: 20_000,
                referenceDate: refDate,
                calendar: Self.utcCalendar
            )
        )

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(name: "GR Yaris", type: .car, currentCounter: 42_000)
        context.insert(vehicle)

        let inspection = DocumentDeadline(
            vehicle: vehicle,
            kind: .revisione,
            title: "Inspection",
            expiryDate: futureDate
        )
        let expiredManufacturer = DocumentDeadline(
            vehicle: vehicle,
            kind: .warrantyManufacturer,
            title: "Factory Warranty",
            expiryDate: pastDate,
            counterLimit: 100_000
        )
        let activeExtended = DocumentDeadline(
            vehicle: vehicle,
            kind: .warrantyExtended,
            title: "Extended Warranty",
            expiryDate: futureDate,
            counterLimit: 120_000
        )

        context.insert(inspection)
        context.insert(expiredManufacturer)
        context.insert(activeExtended)
        try context.save()

        let activeAt42k = BureaucracyEngine.hasActiveWarranty(
            deadlines: vehicle.deadlines,
            currentCounter: vehicle.currentCounter,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(activeAt42k)

        let expiredStatus = BureaucracyEngine.evaluateWarranty(
            deadline: expiredManufacturer,
            currentCounter: vehicle.currentCounter,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(!expiredStatus.isCovered)
        #expect(expiredStatus.expiredByDate)

        // Exceeding the extended warranty counter limit renders all warranties inactive.
        let activeAt125k = BureaucracyEngine.hasActiveWarranty(
            deadlines: vehicle.deadlines,
            currentCounter: 125_000,
            referenceDate: refDate,
            calendar: Self.utcCalendar
        )
        #expect(!activeAt125k)
    }

    @Test("Inspection schedule asks about the latest past due date instead of skipping it")
    func inspectionScheduleDetectsPastDue() throws {
        let date20180514 = try Self.makeDate(year: 2018, month: 5, day: 14)
        let date20200229 = try Self.makeDate(year: 2020, month: 2, day: 29)
        let date20201210 = try Self.makeDate(year: 2020, month: 12, day: 10)
        let date20221130 = try Self.makeDate(year: 2022, month: 11, day: 30)
        let date20221201 = try Self.makeDate(year: 2022, month: 12, day: 1)
        let date20221205 = try Self.makeDate(year: 2022, month: 12, day: 5)
        let date20230115 = try Self.makeDate(year: 2023, month: 1, day: 15)
        let date20240531 = try Self.makeDate(year: 2024, month: 5, day: 31)
        let date20241231 = try Self.makeDate(year: 2024, month: 12, day: 31)
        let date20260228 = try Self.makeDate(year: 2026, month: 2, day: 28)
        let date20260531 = try Self.makeDate(year: 2026, month: 5, day: 31)
        let due = try Self.makeDate(year: 2026, month: 11, day: 30)
        let date20261201 = try Self.makeDate(year: 2026, month: 12, day: 1)
        let date20261205 = try Self.makeDate(year: 2026, month: 12, day: 5)
        let date20261231 = try Self.makeDate(year: 2026, month: 12, day: 31)
        let date20270131 = try Self.makeDate(year: 2027, month: 1, day: 31)

        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20230115,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20270131)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20221201,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20261231)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20221205,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20261231)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20221130,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .pastDue(due)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20221130,
                referenceDate: due,
                calendar: Self.utcCalendar
            ) == .upcoming(due)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20221130,
                referenceDate: date20261201,
                calendar: Self.utcCalendar
            ) == .pastDue(due)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20180514,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .pastDue(date20260531)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20180514,
                referenceDate: date20260531,
                calendar: Self.utcCalendar
            ) == .pastDue(date20240531)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20201210,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .pastDue(date20241231)
        )
        #expect(
            BureaucracyEngine.inspectionSchedule(
                registrationDate: date20200229,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .pastDue(date20260228)
        )

        #expect(BureaucracyEngine.ScheduledDueDate.pastDue(due).isPastDue)
        #expect(!BureaucracyEngine.ScheduledDueDate.upcoming(due).isPastDue)
        #expect(BureaucracyEngine.ScheduledDueDate.pastDue(due).date == due)
        #expect(BureaucracyEngine.ScheduledDueDate.upcoming(due).date == due)
    }

    @Test("Road tax schedule uses the end of the registration month")
    func roadTaxScheduleUsesRegistrationMonth() throws {
        let date20150110 = try Self.makeDate(year: 2015, month: 1, day: 10)
        let date20160229 = try Self.makeDate(year: 2016, month: 2, day: 29)
        let date20191103 = try Self.makeDate(year: 2019, month: 11, day: 3)
        let date20191220 = try Self.makeDate(year: 2019, month: 12, day: 20)
        let date20260131 = try Self.makeDate(year: 2026, month: 1, day: 31)
        let date20260228 = try Self.makeDate(year: 2026, month: 2, day: 28)
        let date20260310 = try Self.makeDate(year: 2026, month: 3, day: 10)
        let date20261130 = try Self.makeDate(year: 2026, month: 11, day: 30)
        let date20261201 = try Self.makeDate(year: 2026, month: 12, day: 1)
        let date20261205 = try Self.makeDate(year: 2026, month: 12, day: 5)
        let date20261231 = try Self.makeDate(year: 2026, month: 12, day: 31)
        let date20270331 = try Self.makeDate(year: 2027, month: 3, day: 31)
        let date20271231 = try Self.makeDate(year: 2027, month: 12, day: 31)

        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20191220,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20261231)
        )
        // 30 Nov 2026 is payable until 31 Dec 2026: not overdue yet.
        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20191103,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20261130)
        )
        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20191103,
                referenceDate: date20261130,
                calendar: Self.utcCalendar
            ) == .upcoming(date20261130)
        )
        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20150110,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .pastDue(date20260131)
        )
        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20160229,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .pastDue(date20260228)
        )
        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20260310,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20270331)
        )
        #expect(
            BureaucracyEngine.roadTaxSchedule(
                registrationDate: date20261201,
                referenceDate: date20261205,
                calendar: Self.utcCalendar
            ) == .upcoming(date20271231)
        )
    }

    @Test("Past due resolution keeps the date unless done")
    func resolveDueDateRules() throws {
        let date20240315 = try Self.makeDate(year: 2024, month: 3, day: 15)
        let date20260220 = try Self.makeDate(year: 2026, month: 2, day: 20)
        let date20260331 = try Self.makeDate(year: 2026, month: 3, day: 31)
        let date20261120 = try Self.makeDate(year: 2026, month: 11, day: 20)
        let completion = try Self.makeDate(year: 2026, month: 11, day: 28)
        let dueDate = try Self.makeDate(year: 2026, month: 11, day: 30)
        let date20270131 = try Self.makeDate(year: 2027, month: 1, day: 31)
        let date20271130 = try Self.makeDate(year: 2027, month: 11, day: 30)
        let date20280229 = try Self.makeDate(year: 2028, month: 2, day: 29)
        let date20281130 = try Self.makeDate(year: 2028, month: 11, day: 30)

        let pastDue = BureaucracyEngine.ScheduledDueDate.pastDue(dueDate)
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .revisione,
                schedule: pastDue,
                choice: nil,
                completionDate: completion,
                calendar: Self.utcCalendar
            ) == dueDate
        )
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .revisione,
                schedule: pastDue,
                choice: .notDone,
                completionDate: completion,
                calendar: Self.utcCalendar
            ) == dueDate
        )
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .revisione,
                schedule: pastDue,
                choice: .done,
                completionDate: completion,
                calendar: Self.utcCalendar
            ) == date20281130
        )
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .revisione,
                schedule: pastDue,
                choice: .done,
                completionDate: date20240315,
                calendar: Self.utcCalendar
            ) == date20260331
        )
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .bollo,
                schedule: pastDue,
                choice: .done,
                completionDate: completion,
                calendar: Self.utcCalendar
            ) == date20271130
        )
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .revisione,
                schedule: .upcoming(date20270131),
                choice: .done,
                completionDate: completion,
                calendar: Self.utcCalendar
            ) == date20270131
        )
        #expect(
            BureaucracyEngine.nextInspectionDate(
                afterCompletionOn: date20261120,
                calendar: Self.utcCalendar
            ) == date20281130
        )
        #expect(
            BureaucracyEngine.nextInspectionDate(
                afterCompletionOn: date20260220,
                calendar: Self.utcCalendar
            ) == date20280229
        )
        #expect(
            BureaucracyEngine.nextRoadTaxDate(
                afterPaying: dueDate,
                calendar: Self.utcCalendar
            ) == date20271130
        )
    }

    @Test("Mark as done proposes the next due date per kind")
    func nextDueDateAfterCompletionRules() throws {
        let date20260831 = try Self.makeDate(year: 2026, month: 8, day: 31)
        let date20261115 = try Self.makeDate(year: 2026, month: 11, day: 15)
        let date20261130 = try Self.makeDate(year: 2026, month: 11, day: 30)
        let completedOn = try Self.makeDate(year: 2026, month: 12, day: 3)
        let date20270228 = try Self.makeDate(year: 2027, month: 2, day: 28)
        let date20271115 = try Self.makeDate(year: 2027, month: 11, day: 15)
        let date20271130 = try Self.makeDate(year: 2027, month: 11, day: 30)
        let date20281231 = try Self.makeDate(year: 2028, month: 12, day: 31)

        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .revisione,
                currentExpiryDate: date20261130,
                completedOn: completedOn,
                recurrenceMonths: 24,
                calendar: Self.utcCalendar
            ) == date20281231
        )
        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .bollo,
                currentExpiryDate: date20261130,
                completedOn: completedOn,
                recurrenceMonths: 12,
                calendar: Self.utcCalendar
            ) == date20271130
        )
        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .assicurazione,
                currentExpiryDate: date20261115,
                completedOn: completedOn,
                recurrenceMonths: 12,
                calendar: Self.utcCalendar
            ) == date20271115
        )
        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .custom,
                currentExpiryDate: date20260831,
                completedOn: completedOn,
                recurrenceMonths: 6,
                calendar: Self.utcCalendar
            ) == date20270228
        )
        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .warrantyManufacturer,
                currentExpiryDate: date20260831,
                completedOn: completedOn,
                recurrenceMonths: 12,
                calendar: Self.utcCalendar
            ) == nil
        )
        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .revisione,
                currentExpiryDate: date20261130,
                completedOn: completedOn,
                recurrenceMonths: nil,
                calendar: Self.utcCalendar
            ) == nil
        )
        #expect(
            BureaucracyEngine.nextDueDateAfterCompletion(
                kind: .bollo,
                currentExpiryDate: date20261130,
                completedOn: completedOn,
                recurrenceMonths: 0,
                calendar: Self.utcCalendar
            ) == nil
        )
    }

    @MainActor
    @Test("markCompleted updates expiryDate and honours a custom date")
    func markCompletedUpdatesDeadline() throws {
        let date20261130 = try Self.makeDate(year: 2026, month: 11, day: 30)
        let completedOn = try Self.makeDate(year: 2026, month: 12, day: 3)
        let warrantyExpiry = try Self.makeDate(year: 2027, month: 6, day: 30)
        let nextTax = try Self.makeDate(year: 2027, month: 11, day: 30)
        let customNext = try Self.makeDate(year: 2028, month: 1, day: 15)

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(name: "Test Vehicle", type: .motorcycle, trackUsageMode: .roadOnly)
        context.insert(vehicle)

        let roadTax = BureaucracyEngine.makeDeadline(
            from: BureaucracyEngine.DeadlineDraft(
                kind: .bollo,
                title: "Road Tax",
                expiryDate: date20261130,
                recurrenceMonths: 12
            ),
            vehicle: vehicle
        )
        context.insert(roadTax)

        let warranty = BureaucracyEngine.makeDeadline(
            from: BureaucracyEngine.DeadlineDraft(
                kind: .warrantyManufacturer,
                title: "Factory Warranty",
                expiryDate: warrantyExpiry
            ),
            vehicle: vehicle
        )
        context.insert(warranty)
        try context.save()

        let proposed = BureaucracyEngine.markCompleted(
            deadline: roadTax,
            completedOn: completedOn,
            calendar: Self.utcCalendar
        )
        #expect(proposed == nextTax)
        #expect(roadTax.expiryDate == nextTax)

        let custom = BureaucracyEngine.markCompleted(
            deadline: roadTax,
            completedOn: completedOn,
            customNextDueDate: customNext,
            calendar: Self.utcCalendar
        )
        #expect(custom == customNext)
        #expect(roadTax.expiryDate == customNext)

        let unchanged = BureaucracyEngine.markCompleted(
            deadline: warranty,
            completedOn: completedOn,
            calendar: Self.utcCalendar
        )
        #expect(unchanged == nil)
        #expect(warranty.expiryDate == warrantyExpiry)
    }

    @Test("Road tax payment deadline is the end of the following month")
    func roadTaxPaymentDeadlineRule() throws {
        let cases: [(due: (Int, Int, Int), deadline: (Int, Int, Int))] = [
            ((2026, 11, 30), (2026, 12, 31)),
            ((2026, 12, 31), (2027, 1, 31)),
            ((2028, 1, 31), (2028, 2, 29)),
            ((2027, 1, 31), (2027, 2, 28)),
            ((2026, 3, 15), (2026, 4, 30))
        ]
        for item in cases {
            let due = try Self.makeDate(year: item.due.0, month: item.due.1, day: item.due.2)
            let expected = try Self.makeDate(year: item.deadline.0, month: item.deadline.1, day: item.deadline.2)
            #expect(BureaucracyEngine.roadTaxPaymentDeadline(dueDate: due, calendar: Self.utcCalendar) == expected)
        }
    }

    @Test("Status date uses the payment deadline only for road tax")
    func statusDateRule() throws {
        let due = try Self.makeDate(year: 2026, month: 11, day: 30)
        let deadline = try Self.makeDate(year: 2026, month: 12, day: 31)
        let reference = try Self.makeDate(year: 2026, month: 12, day: 5)

        #expect(BureaucracyEngine.statusDate(kind: .bollo, expiryDate: due, calendar: Self.utcCalendar) == deadline)
        for kind in [DeadlineKind.revisione, .assicurazione, .warrantyManufacturer, .warrantyExtended, .custom] {
            #expect(BureaucracyEngine.statusDate(kind: kind, expiryDate: due, calendar: Self.utcCalendar) == due)
        }
        #expect(BureaucracyEngine.scheduleForDueDate(kind: .bollo, dueDate: due, referenceDate: reference, calendar: Self.utcCalendar) == .upcoming(due))
        #expect(BureaucracyEngine.scheduleForDueDate(kind: .revisione, dueDate: due, referenceDate: reference, calendar: Self.utcCalendar) == .pastDue(due))
        #expect(BureaucracyEngine.scheduleForDueDate(kind: .bollo, dueDate: due, referenceDate: deadline, calendar: Self.utcCalendar) == .upcoming(due))
        let dayAfter = try Self.makeDate(year: 2027, month: 1, day: 1)
        #expect(BureaucracyEngine.scheduleForDueDate(kind: .bollo, dueDate: due, referenceDate: dayAfter, calendar: Self.utcCalendar) == .pastDue(due))
    }

    @Test("Road tax schedule honours the payment window across year ends and February")
    func roadTaxSchedulePaymentWindow() throws {
        // (registration, reference, expected due, expected past due)
        let cases: [((Int, Int, Int), (Int, Int, Int), (Int, Int, Int), Bool)] = [
            ((2019, 11, 3), (2026, 12, 31), (2026, 11, 30), false), // last payment day
            ((2019, 11, 3), (2027, 1, 1), (2026, 11, 30), true),    // day after the deadline
            ((2019, 12, 20), (2027, 1, 10), (2026, 12, 31), false), // December due, paid in January
            ((2019, 12, 20), (2027, 2, 1), (2026, 12, 31), true),
            ((2020, 1, 15), (2028, 2, 29), (2028, 1, 31), false),   // leap-year February deadline
            ((2020, 1, 15), (2028, 3, 1), (2028, 1, 31), true),
            ((2019, 1, 15), (2027, 2, 28), (2027, 1, 31), false),   // non-leap February deadline
            ((2019, 3, 10), (2027, 2, 15), (2026, 3, 31), true),    // last year's unpaid month is not skipped
            ((2026, 3, 10), (2027, 2, 15), (2027, 3, 31), false)    // first due one year after registration
        ]
        for item in cases {
            let registration = try Self.makeDate(year: item.0.0, month: item.0.1, day: item.0.2)
            let reference = try Self.makeDate(year: item.1.0, month: item.1.1, day: item.1.2)
            let due = try Self.makeDate(year: item.2.0, month: item.2.1, day: item.2.2)
            let expected: BureaucracyEngine.ScheduledDueDate = item.3 ? .pastDue(due) : .upcoming(due)
            #expect(
                BureaucracyEngine.roadTaxSchedule(
                    registrationDate: registration,
                    referenceDate: reference,
                    calendar: Self.utcCalendar
                ) == expected
            )
        }

        let pastDueFebruary = try Self.makeDate(year: 2028, month: 2, day: 29)
        let nextFebruary = try Self.makeDate(year: 2029, month: 2, day: 28)
        #expect(
            BureaucracyEngine.resolveDueDate(
                kind: .bollo,
                schedule: .pastDue(pastDueFebruary),
                choice: .done,
                completionDate: pastDueFebruary,
                calendar: Self.utcCalendar
            ) == nextFebruary
        )
    }

    @Test("Road tax due month is the registration month; recorded due month only without registration")
    func roadTaxDueMonthSource() throws {
        let calendar = Self.utcCalendar
        let registration = try Self.makeDate(year: 2022, month: 11, day: 10)
        let recordedInMarch = try Self.makeDate(year: 2027, month: 3, day: 31)
        #expect(BureaucracyEngine.roadTaxDueMonth(registrationDate: registration, recordedDueDate: recordedInMarch, calendar: calendar) == 11)
        #expect(BureaucracyEngine.roadTaxDueMonth(registrationDate: nil, recordedDueDate: recordedInMarch, calendar: calendar) == 3)
        #expect(BureaucracyEngine.roadTaxDueMonth(registrationDate: nil, recordedDueDate: nil, calendar: calendar) == nil)
    }

    @Test("Receipt settles the November due date paid on time, in the window, late or early")
    func roadTaxReceiptSettledYearNovember() throws {
        let calendar = Self.utcCalendar
        let nov2025 = try Self.makeDate(year: 2025, month: 11, day: 30)
        let nov2026 = try Self.makeDate(year: 2026, month: 11, day: 30)
        let nov2027 = try Self.makeDate(year: 2027, month: 11, day: 30)
        let nov2028 = try Self.makeDate(year: 2028, month: 11, day: 30)
        // (payment date, expected settled due date, expected next due date)
        let cases: [(Date, Date, Date)] = [
            (try Self.makeDate(year: 2026, month: 11, day: 15), nov2026, nov2027), // on time
            (try Self.makeDate(year: 2026, month: 12, day: 20), nov2026, nov2027), // within the payment window
            (try Self.makeDate(year: 2027, month: 1, day: 15), nov2026, nov2027),  // late
            (try Self.makeDate(year: 2027, month: 8, day: 31), nov2026, nov2027),  // very late
            (try Self.makeDate(year: 2026, month: 9, day: 1), nov2026, nov2027),   // 2 months early
            (try Self.makeDate(year: 2027, month: 9, day: 1), nov2027, nov2028),   // early for the next year
            (try Self.makeDate(year: 2026, month: 8, day: 31), nov2025, nov2026)   // late payment of the previous year
        ]
        for (payment, settled, next) in cases {
            let outcome = try #require(BureaucracyEngine.roadTaxReceiptOutcome(paymentDate: payment, dueMonth: 11, calendar: calendar))
            #expect(outcome.settledDueDate == settled)
            #expect(outcome.nextDueDate == next)
        }
    }

    @Test("Receipt rule across the year boundary, leap February and invalid months")
    func roadTaxReceiptEdgeMonths() throws {
        let calendar = Self.utcCalendar
        let januaryPayment = try Self.makeDate(year: 2026, month: 11, day: 15)
        let january = try #require(BureaucracyEngine.roadTaxReceiptOutcome(
            paymentDate: januaryPayment, dueMonth: 1, calendar: calendar))
        let jan2027 = try Self.makeDate(year: 2027, month: 1, day: 31)
        let jan2028 = try Self.makeDate(year: 2028, month: 1, day: 31)
        #expect(january.settledDueDate == jan2027)
        #expect(january.nextDueDate == jan2028)

        let lateJanuaryPayment = try Self.makeDate(year: 2026, month: 10, day: 31)
        let lateJanuary = try #require(BureaucracyEngine.roadTaxReceiptOutcome(
            paymentDate: lateJanuaryPayment, dueMonth: 1, calendar: calendar))
        let jan2026 = try Self.makeDate(year: 2026, month: 1, day: 31)
        #expect(lateJanuary.settledDueDate == jan2026)
        #expect(lateJanuary.nextDueDate == jan2027)

        let februaryPayment = try Self.makeDate(year: 2028, month: 2, day: 10)
        let february = try #require(BureaucracyEngine.roadTaxReceiptOutcome(
            paymentDate: februaryPayment, dueMonth: 2, calendar: calendar))
        let feb2028 = try Self.makeDate(year: 2028, month: 2, day: 29)
        let feb2029 = try Self.makeDate(year: 2029, month: 2, day: 28)
        #expect(february.settledDueDate == feb2028)
        #expect(february.nextDueDate == feb2029)

        let anyPayment = try Self.makeDate(year: 2026, month: 5, day: 5)
        #expect(BureaucracyEngine.roadTaxReceiptOutcome(paymentDate: anyPayment, dueMonth: 0, calendar: calendar) == nil)
        #expect(BureaucracyEngine.roadTaxReceiptOutcome(paymentDate: anyPayment, dueMonth: 13, calendar: calendar) == nil)
    }

    @Test("Receipt next due date equals Mark as Paid on the settled due date")
    func roadTaxReceiptMatchesMarkAsPaid() throws {
        let calendar = Self.utcCalendar
        let payment = try Self.makeDate(year: 2026, month: 12, day: 20)
        let outcome = try #require(BureaucracyEngine.roadTaxReceiptOutcome(paymentDate: payment, dueMonth: 11, calendar: calendar))
        let markAsPaid = BureaucracyEngine.nextDueDateAfterCompletion(
            kind: .bollo,
            currentExpiryDate: outcome.settledDueDate,
            completedOn: payment,
            recurrenceMonths: 12,
            calendar: calendar
        )
        #expect(markAsPaid == outcome.nextDueDate)
        let paymentDeadline = try Self.makeDate(year: 2026, month: 12, day: 31)
        #expect(BureaucracyEngine.roadTaxPaymentDeadline(dueDate: outcome.settledDueDate, calendar: calendar) == paymentDeadline)
    }
}
