import Foundation
import Testing
@testable import Overstint

@Suite("WizardBureaucracyDraft")
struct WizardBureaucracyDraftTests {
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

    private static func referenceDay() throws -> Date {
        try makeDate(year: 2026, month: 12, day: 5)
    }

    private static func makeDraft(for mode: TrackUsageMode = .roadOnly) throws -> WizardBureaucracyDraft {
        let reference = try referenceDay()
        return WizardBureaucracyDraft.makeDefault(for: mode, referenceDate: reference, calendar: utcCalendar)
    }

    private static func recalculate(_ draft: inout WizardBureaucracyDraft) throws {
        let reference = try referenceDay()
        draft.recalculateRoadDeadlines(referenceDate: reference, calendar: utcCalendar)
    }

    /// Draft whose inspection (30 Nov 2026) is past due on the reference day.
    private static func makePastDueInspectionDraft() throws -> WizardBureaucracyDraft {
        var draft = try makeDraft()
        draft.registrationDate = try makeDate(year: 2022, month: 11, day: 30)
        try recalculate(&draft)
        return draft
    }

    @Test("road defaults derive both dates from the registration date")
    func roadDefaults() throws {
        let draft = try Self.makeDraft()
        let reference = try Self.referenceDay()
        let inspectionDue = try Self.makeDate(year: 2030, month: 12, day: 31)
        let roadTaxDue = try Self.makeDate(year: 2027, month: 12, day: 31)

        #expect(draft.hasRegistrationDate == true)
        #expect(draft.registrationDate == reference)
        #expect(draft.inspectionSchedule == .upcoming(inspectionDue))
        #expect(draft.inspectionDate == inspectionDue)
        #expect(draft.roadTaxSchedule == .upcoming(roadTaxDue))
        #expect(draft.roadTaxDate == roadTaxDue)
        #expect(draft.inspectionChoice == nil)
        #expect(draft.roadTaxChoice == nil)
    }

    @Test("track-only defaults have no schedules")
    func trackOnlyDefaults() throws {
        let draft = try Self.makeDraft(for: .trackOnly)

        #expect(draft.hasRegistrationDate == false)
        #expect(draft.inspectionSchedule == nil)
        #expect(draft.roadTaxSchedule == nil)
    }

    @Test("past-due inspection resolves according to the answer and keeps it")
    func pastDueInspection() throws {
        var draft = try Self.makePastDueInspectionDraft()
        let due = try Self.makeDate(year: 2026, month: 11, day: 30)
        let completion = try Self.makeDate(year: 2026, month: 11, day: 28)
        let next = try Self.makeDate(year: 2028, month: 11, day: 30)

        #expect(draft.inspectionSchedule == .pastDue(due))
        #expect(draft.inspectionDate == due)
        #expect(draft.inspectionCompletionDate == due)
        #expect(draft.resolvedInspectionDate(calendar: Self.utcCalendar) == due)

        draft.inspectionChoice = .notDone
        #expect(draft.resolvedInspectionDate(calendar: Self.utcCalendar) == due)

        draft.inspectionChoice = .done
        draft.inspectionCompletionDate = completion
        #expect(draft.resolvedInspectionDate(calendar: Self.utcCalendar) == next)

        try Self.recalculate(&draft)
        #expect(draft.inspectionChoice == .done)
    }

    @Test("a different past-due date resets the answer")
    func changedRegistrationResetsAnswer() throws {
        var draft = try Self.makePastDueInspectionDraft()
        draft.inspectionChoice = .done
        draft.registrationDate = try Self.makeDate(year: 2022, month: 10, day: 15)
        try Self.recalculate(&draft)
        let due = try Self.makeDate(year: 2026, month: 10, day: 31)

        #expect(draft.inspectionChoice == nil)
        #expect(draft.inspectionSchedule == .pastDue(due))
    }

    @Test("manual inspection date survives recalculation")
    func manualInspectionOverride() throws {
        var draft = try Self.makeDraft()
        let manual = try Self.makeDate(year: 2027, month: 3, day: 31)
        draft.hasManualInspectionOverride = true
        draft.inspectionDate = manual
        draft.registrationDate = try Self.makeDate(year: 2018, month: 5, day: 14)
        try Self.recalculate(&draft)

        #expect(draft.inspectionDate == manual)
        #expect(draft.inspectionSchedule == nil)
        #expect(draft.resolvedInspectionDate(calendar: Self.utcCalendar) == manual)
    }

    @Test("past-due road tax marked paid moves one year ahead")
    func pastDueRoadTax() throws {
        var draft = try Self.makeDraft()
        draft.registrationDate = try Self.makeDate(year: 2019, month: 9, day: 3)
        try Self.recalculate(&draft)
        let due = try Self.makeDate(year: 2026, month: 9, day: 30)
        let next = try Self.makeDate(year: 2027, month: 9, day: 30)

        #expect(draft.roadTaxSchedule == .pastDue(due))
        #expect(draft.roadTaxDate == due)

        draft.roadTaxChoice = .done
        #expect(draft.resolvedRoadTaxDate(calendar: Self.utcCalendar) == next)
    }

    @Test("road tax still inside its payment window asks nothing")
    func roadTaxInsidePaymentWindow() throws {
        var draft = try Self.makeDraft()
        draft.registrationDate = try Self.makeDate(year: 2019, month: 11, day: 3)
        try Self.recalculate(&draft)
        let due = try Self.makeDate(year: 2026, month: 11, day: 30)

        #expect(draft.roadTaxSchedule == .upcoming(due))
        #expect(draft.roadTaxDate == due)
        #expect(draft.resolvedRoadTaxDate(calendar: Self.utcCalendar) == due)
    }

    @Test("manual road tax date survives recalculation")
    func manualRoadTaxOverride() throws {
        var draft = try Self.makeDraft()
        let manual = try Self.makeDate(year: 2027, month: 5, day: 31)
        draft.hasManualRoadTaxOverride = true
        draft.roadTaxDate = manual
        draft.registrationDate = try Self.makeDate(year: 2019, month: 11, day: 3)
        try Self.recalculate(&draft)

        #expect(draft.roadTaxDate == manual)
        #expect(draft.roadTaxSchedule == nil)
        #expect(draft.resolvedRoadTaxDate(calendar: Self.utcCalendar) == manual)
    }

    @Test("turning the registration date off keeps an unanswered past-due question")
    func registrationOffKeepsQuestion() throws {
        var draft = try Self.makePastDueInspectionDraft()
        let due = try Self.makeDate(year: 2026, month: 11, day: 30)
        draft.hasRegistrationDate = false
        try Self.recalculate(&draft)

        #expect(draft.inspectionSchedule == .pastDue(due))
        #expect(draft.inspectionChoice == nil)
        #expect(draft.inspectionDate == due)
        #expect(draft.resolvedInspectionDate(calendar: Self.utcCalendar) == due)
        #expect(draft.roadTaxSchedule == nil) // 30 Nov 2026 is still payable until 31 Dec
        #expect(draft.roadTaxDate == due)

        try Self.recalculate(&draft)
        #expect(draft.inspectionSchedule == .pastDue(due))
        #expect(draft.inspectionDate == due)
    }

    @Test("turning the registration date off keeps the answered next dates")
    func registrationOffKeepsAnsweredDates() throws {
        var draft = try Self.makeDraft()
        draft.registrationDate = try Self.makeDate(year: 2022, month: 9, day: 15)
        try Self.recalculate(&draft)
        let due = try Self.makeDate(year: 2026, month: 9, day: 30)
        #expect(draft.inspectionSchedule == .pastDue(due))
        #expect(draft.roadTaxSchedule == .pastDue(due))

        draft.inspectionChoice = .done
        draft.inspectionCompletionDate = try Self.makeDate(year: 2026, month: 10, day: 10)
        draft.roadTaxChoice = .done
        draft.hasRegistrationDate = false
        try Self.recalculate(&draft)

        let nextInspection = try Self.makeDate(year: 2028, month: 10, day: 31)
        let nextRoadTax = try Self.makeDate(year: 2027, month: 9, day: 30)
        #expect(draft.inspectionSchedule == nil)
        #expect(draft.inspectionChoice == nil)
        #expect(draft.inspectionDate == nextInspection)
        #expect(draft.resolvedInspectionDate(calendar: Self.utcCalendar) == nextInspection)
        #expect(draft.roadTaxSchedule == nil)
        #expect(draft.roadTaxChoice == nil)
        #expect(draft.roadTaxDate == nextRoadTax)
        #expect(draft.resolvedRoadTaxDate(calendar: Self.utcCalendar) == nextRoadTax)

        draft.hasRegistrationDate = true
        try Self.recalculate(&draft)
        #expect(draft.inspectionSchedule == .pastDue(due))
        #expect(draft.roadTaxSchedule == .pastDue(due))
        #expect(draft.inspectionChoice == nil)
    }

    @Test("turning the registration date off leaves manual dates alone")
    func registrationOffKeepsManualDates() throws {
        var draft = try Self.makePastDueInspectionDraft()
        let manual = try Self.makeDate(year: 2025, month: 1, day: 31)
        draft.hasManualInspectionOverride = true
        draft.inspectionDate = manual
        draft.inspectionSchedule = nil
        draft.hasRegistrationDate = false
        try Self.recalculate(&draft)

        #expect(draft.inspectionDate == manual)
        #expect(draft.inspectionSchedule == nil)
    }

    @Test("F1: an untouched registration date does not place a road tax receipt; setting it does")
    func receiptWaitsForRegistrationDate() throws {
        let reference = try Self.referenceDay()
        var draft = try Self.makeDraft()
        let ruleDate = draft.roadTaxDate
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2026, month: 11, day: 10)

        #expect(draft.registrationDateForReceipts == nil)
        #expect(draft.loadedRoadTaxReceiptOutcome(calendar: Self.utcCalendar) == nil)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        #expect(draft.roadTaxDate == ruleDate)
        #expect(!draft.hasManualRoadTaxOverride)
        #expect(!draft.isRoadTaxDateFromReceipt)

        draft.registrationDate = try Self.makeDate(year: 2015, month: 11, day: 3)
        draft.isRegistrationDateSet = true
        try Self.recalculate(&draft)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        let settled = try Self.makeDate(year: 2026, month: 11, day: 30)
        let next = try Self.makeDate(year: 2027, month: 11, day: 30)
        #expect(draft.roadTaxDate == next)
        #expect(draft.hasManualRoadTaxOverride)
        #expect(draft.isRoadTaxDateFromReceipt)
        #expect(draft.resolvedRoadTaxDate(calendar: Self.utcCalendar) == next)
        #expect(draft.loadedRoadTaxReceiptOutcome(calendar: Self.utcCalendar)?.settledDueDate == settled)
    }

    @Test("F1: a receipt date follows a later registration change")
    func receiptFollowsRegistrationChange() throws {
        let reference = try Self.referenceDay()
        var draft = try Self.makeDraft()
        draft.isRegistrationDateSet = true
        draft.registrationDate = try Self.makeDate(year: 2015, month: 12, day: 10)
        try Self.recalculate(&draft)
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2026, month: 11, day: 10)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        let december = try Self.makeDate(year: 2027, month: 12, day: 31)
        #expect(draft.roadTaxDate == december)

        draft.registrationDate = try Self.makeDate(year: 2015, month: 11, day: 3)
        try Self.recalculate(&draft)
        #expect(draft.roadTaxDate == december)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        let november = try Self.makeDate(year: 2027, month: 11, day: 30)
        #expect(draft.roadTaxDate == november)
        #expect(draft.isRoadTaxDateFromReceipt)
    }

    @Test("F1: a road tax date picked by the user is never recomputed from the receipt")
    func pickedRoadTaxDateIsKept() throws {
        let reference = try Self.referenceDay()
        var draft = try Self.makeDraft()
        let picked = try Self.makeDate(year: 2027, month: 5, day: 31)
        draft.isRegistrationDateSet = true
        draft.registrationDate = try Self.makeDate(year: 2015, month: 11, day: 3)
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2026, month: 11, day: 10)
        draft.hasManualRoadTaxOverride = true
        draft.roadTaxDate = picked
        draft.roadTaxEditedFields = [.expiryDate]
        try Self.recalculate(&draft)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        #expect(draft.roadTaxDate == picked)
        #expect(!draft.isRoadTaxDateFromReceipt)
    }

    @Test("F1: a receipt older than the rule's date gives the rule's date back")
    func olderReceiptRestoresRule() throws {
        let reference = try Self.referenceDay()
        var draft = try Self.makeDraft()
        draft.isRegistrationDateSet = true
        draft.registrationDate = try Self.makeDate(year: 2015, month: 11, day: 3)
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2024, month: 11, day: 20)
        draft.hasManualRoadTaxOverride = true
        draft.isRoadTaxDateFromReceipt = true
        draft.roadTaxDate = try Self.makeDate(year: 2027, month: 12, day: 31)
        try Self.recalculate(&draft)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        let rule = try Self.makeDate(year: 2026, month: 11, day: 30)
        #expect(!draft.hasManualRoadTaxOverride)
        #expect(!draft.isRoadTaxDateFromReceipt)
        #expect(draft.resolvedRoadTaxDate(calendar: Self.utcCalendar) == rule)
    }

    @Test("F1: registration date turned off makes it unknown for receipts again")
    func registrationOffIsUnknownForReceipts() throws {
        var draft = try Self.makeDraft()
        draft.isRegistrationDateSet = true
        #expect(draft.registrationDateForReceipts != nil)
        draft.hasRegistrationDate = false
        #expect(draft.registrationDateForReceipts == nil)
    }

    @Test("G1: a replacement receipt without a payment date gives the rule's date back")
    func unreadableReceiptRestoresRule() throws {
        let reference = try Self.referenceDay()
        var draft = try Self.makeDraft()
        draft.isRegistrationDateSet = true
        draft.registrationDate = try Self.makeDate(year: 2015, month: 11, day: 3)
        try Self.recalculate(&draft)
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2026, month: 11, day: 10)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        #expect(draft.isRoadTaxDateFromReceipt)

        draft.forgetRoadTaxReceiptDate(referenceDate: reference, calendar: Self.utcCalendar)
        let novemberRule = BureaucracyEngine.roadTaxSchedule(
            registrationDate: draft.registrationDate,
            referenceDate: reference,
            calendar: Self.utcCalendar
        ).date
        #expect(draft.roadTaxReceiptPaymentDate == nil)
        #expect(!draft.isRoadTaxDateFromReceipt)
        #expect(!draft.hasManualRoadTaxOverride)
        #expect(draft.roadTaxDate == novemberRule)

        // A later registration change follows the rule again.
        draft.registrationDate = try Self.makeDate(year: 2015, month: 12, day: 10)
        try Self.recalculate(&draft)
        draft.applyLoadedRoadTaxReceipt(referenceDate: reference, calendar: Self.utcCalendar)
        let decemberRule = BureaucracyEngine.roadTaxSchedule(
            registrationDate: draft.registrationDate,
            referenceDate: reference,
            calendar: Self.utcCalendar
        ).date
        #expect(!draft.isRoadTaxDateFromReceipt)
        #expect(draft.roadTaxDate == decemberRule)
    }

    @Test("G1: a road tax date picked by the user stays when an unreadable receipt is loaded")
    func unreadableReceiptKeepsPickedDate() throws {
        let reference = try Self.referenceDay()
        var draft = try Self.makeDraft()
        let picked = try Self.makeDate(year: 2027, month: 5, day: 31)
        draft.isRegistrationDateSet = true
        draft.registrationDate = try Self.makeDate(year: 2015, month: 11, day: 3)
        draft.hasManualRoadTaxOverride = true
        draft.roadTaxDate = picked
        draft.roadTaxEditedFields = [.expiryDate]
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2026, month: 11, day: 10)

        draft.forgetRoadTaxReceiptDate(referenceDate: reference, calendar: Self.utcCalendar)
        #expect(draft.roadTaxReceiptPaymentDate == nil)
        #expect(draft.hasManualRoadTaxOverride)
        #expect(draft.roadTaxDate == picked)
    }

    @Test("G6: confirming the default registration date places a loaded road tax receipt")
    func confirmRegistrationDatePlacesReceipt() throws {
        var draft = try Self.makeDraft()
        draft.registrationDate = try Self.referenceDay()
        draft.roadTaxReceiptPaymentDate = try Self.makeDate(year: 2026, month: 12, day: 5)
        #expect(!draft.isRegistrationDateSet)
        #expect(draft.registrationDateForReceipts == nil)
        #expect(draft.loadedRoadTaxReceiptOutcome(calendar: Self.utcCalendar) == nil)

        draft.confirmRegistrationDate()
        #expect(draft.isRegistrationDateSet)
        #expect(draft.registrationDateForReceipts == draft.registrationDate)
        let outcome = try #require(draft.loadedRoadTaxReceiptOutcome(calendar: Self.utcCalendar))
        #expect(Self.utcCalendar.component(.month, from: outcome.settledDueDate) == 12)
        #expect(Self.utcCalendar.component(.year, from: outcome.settledDueDate) == 2026)
        #expect(Self.utcCalendar.component(.year, from: outcome.nextDueDate) == 2027)
    }

    @Test("G6: confirming does nothing while the registration date is off")
    func confirmRegistrationDateWhenOff() throws {
        var draft = try Self.makeDraft()
        draft.hasRegistrationDate = false
        draft.confirmRegistrationDate()
        #expect(!draft.isRegistrationDateSet)
        #expect(draft.registrationDateForReceipts == nil)
    }

    @Test("G7: only documents not referenced by the saved vehicle are listed for deletion")
    func unusedDocumentPathsFollowCardsAndRoadLegal() throws {
        let insurance = "documents/TEST-insurance.pdf"
        let roadTax = "documents/TEST-roadtax.pdf"
        var draft = try Self.makeDraft()
        draft.insuranceDocumentPath = insurance
        draft.roadTaxDocumentPath = roadTax
        draft.enableInsurance = true
        draft.enableRoadTax = true
        #expect(draft.unusedDocumentPaths(isRoadLegal: true).isEmpty)

        draft.enableInsurance = false
        #expect(draft.unusedDocumentPaths(isRoadLegal: true) == [insurance])

        draft.enableInsurance = true
        draft.enableRoadTax = false
        #expect(draft.unusedDocumentPaths(isRoadLegal: true) == [roadTax])

        draft.enableRoadTax = true
        #expect(draft.unusedDocumentPaths(isRoadLegal: false) == [insurance, roadTax])

        draft.insuranceDocumentPath = nil
        draft.enableRoadTax = false
        #expect(draft.unusedDocumentPaths(isRoadLegal: true) == [roadTax])
    }

    @Test("Document read flags start off and either one marks a read in progress (Phase 5.1)")
    func documentReadFlags() throws {
        var draft = try Self.makeDraft()
        #expect(!draft.isReadingDocument)
        draft.isReadingInsuranceDocument = true
        #expect(draft.isReadingDocument)
        draft.isReadingInsuranceDocument = false
        draft.isReadingRoadTaxDocument = true
        #expect(draft.isReadingDocument)
    }
}
