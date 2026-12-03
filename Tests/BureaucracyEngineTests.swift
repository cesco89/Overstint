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

    @Test("suggestedNextInspectionDate steps forward in +2y increments for vehicles older than 4 years")
    func suggestedNextInspectionDateStepsForward() throws {
        let reg2018 = try Self.makeDate(year: 2018, month: 5, day: 14)

        // Past first (2022), second (2024), and third (2026-05-31) checks -> advances to 2028-05-31.
        let afterMay2026 = try Self.makeDate(year: 2026, month: 6, day: 15)
        let next2028 = BureaucracyEngine.suggestedNextInspectionDate(
            registrationDate: reg2018,
            referenceDate: afterMay2026,
            calendar: Self.utcCalendar
        )
        #expect(next2028 == (try Self.makeDate(year: 2028, month: 5, day: 31)))

        // On exact due day (2026-05-31), keeps today-due date rather than jumping ahead.
        let exactDueDay = try Self.makeDate(year: 2026, month: 5, day: 31)
        let dueToday = BureaucracyEngine.suggestedNextInspectionDate(
            registrationDate: reg2018,
            referenceDate: exactDueDay,
            calendar: Self.utcCalendar
        )
        #expect(dueToday == exactDueDay)

        // Leap-year registration steps from 2024-02-29 to 2026-02-28 when referenceDate is in 2025.
        let regLeap = try Self.makeDate(year: 2020, month: 2, day: 29)
        let march2025 = try Self.makeDate(year: 2025, month: 3, day: 1)
        let nextLeapRenewal = BureaucracyEngine.suggestedNextInspectionDate(
            registrationDate: regLeap,
            referenceDate: march2025,
            calendar: Self.utcCalendar
        )
        #expect(nextLeapRenewal == (try Self.makeDate(year: 2026, month: 2, day: 28)))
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

    @Test("Road tax default rolls forward to the next upcoming renewal instead of an already expired date")
    func roadTaxDefaultRollsForwardToUpcomingRenewal() throws {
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
        #expect(olderDrafts.last?.expiryDate == (try Self.makeDate(year: 2025, month: 5, day: 31)))
        #expect(olderDrafts.last?.recurrenceMonths == 12)

        let recentRegistration = try Self.makeDate(year: 2024, month: 6, day: 20)
        let recentRenewal = BureaucracyEngine.suggestedNextRoadTaxDate(
            anchorDate: recentRegistration,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(recentRenewal == (try Self.makeDate(year: 2025, month: 6, day: 30)))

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
}
