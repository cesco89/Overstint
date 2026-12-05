import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("DeadlineDocumentApplier")
struct DeadlineDocumentApplierTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func makeDate(year: Int, month: Int, day: Int) throws -> Date {
        let components = DateComponents(calendar: utcCalendar, timeZone: .gmt, year: year, month: month, day: day)
        return try #require(utcCalendar.date(from: components))
    }

    private static func emptyForm(expiry: Date) -> DeadlineFormValues {
        DeadlineFormValues(expiryDate: expiry, cost: nil, providerName: "", policyNumber: "", notes: "")
    }

    private static func insuranceDocument() throws -> ParsedDeadlineDocument {
        ParsedDeadlineDocument(
            expiryDate: try makeDate(year: 2027, month: 3, day: 15),
            cost: 343.63,
            providerName: "TESTASSICURAZIONI S.p.A.",
            policyOrContractNumber: "1234567890",
            paymentDate: try makeDate(year: 2026, month: 3, day: 14),
            intermediaryName: "AGENZIA TEST SRL"
        )
    }

    private static func receipt(paidOn date: Date, cost: Double? = 187.45) -> ParsedDeadlineDocument {
        ParsedDeadlineDocument(
            expiryDate: nil,
            cost: cost,
            providerName: "BANCA TEST",
            policyOrContractNumber: "000012345678",
            paymentDate: date,
            intermediaryName: nil
        )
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

    @Test("Insurance fills every field, agency and payment date go to the notes")
    func insuranceFillsAllFields() throws {
        let defaultExpiry = try Self.makeDate(year: 2027, month: 12, day: 5)
        let fill = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: Self.emptyForm(expiry: defaultExpiry),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .it,
            calendar: Self.utcCalendar
        )
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(fill.values.expiryDate == expiry)
        #expect(fill.values.cost == 343.63)
        #expect(fill.values.providerName == "TESTASSICURAZIONI S.p.A.")
        #expect(fill.values.policyNumber == "1234567890")
        #expect(fill.values.notes.hasPrefix("Agenzia: AGENZIA TEST SRL\nPagato il "))
        #expect(fill.values.notes.contains("2026"))
        #expect(fill.filledFields == Set(DeadlineDocumentField.allCases))
        #expect(fill.foundAnything)
        #expect(!fill.isOlderThanRecorded)
        #expect(fill.documentDate == expiry)
        #expect(fill.documentCost == 343.63)
    }

    @Test("Fields typed by the user are never overwritten; notes are appended once")
    func userEditedFieldsAreKept() throws {
        let defaultExpiry = try Self.makeDate(year: 2027, month: 12, day: 5)
        let form = DeadlineFormValues(
            expiryDate: defaultExpiry,
            cost: 300,
            providerName: "MY INSURER",
            policyNumber: "",
            notes: "Own note"
        )
        let first = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: form,
            userEdited: [.cost, .provider],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(first.values.cost == 300)
        #expect(first.values.providerName == "MY INSURER")
        #expect(first.values.policyNumber == "1234567890")
        #expect(!first.filledFields.contains(.cost))
        #expect(!first.filledFields.contains(.provider))
        #expect(first.values.notes.hasPrefix("Own note\nAgency: AGENZIA TEST SRL\nPaid on "))

        let second = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: first.values,
            userEdited: [.cost, .provider],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(second.values.notes == first.values.notes)
        #expect(!second.filledFields.contains(.notes))
    }

    @Test("Insurance older than the saved deadline is flagged and keeps its own date and cost")
    func olderInsuranceIsFlagged() throws {
        let recorded = try Self.makeDate(year: 2027, month: 6, day: 30)
        let fill = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: Self.emptyForm(expiry: recorded),
            userEdited: [],
            recordedExpiryDate: recorded,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        let documentExpiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(fill.isOlderThanRecorded)
        #expect(fill.documentDate == documentExpiry)
        #expect(fill.documentCost == 343.63)
    }

    @Test("Nothing read: form unchanged and nothing found")
    func nothingRead() throws {
        let form = Self.emptyForm(expiry: try Self.makeDate(year: 2027, month: 1, day: 1))
        let fill = DeadlineDocumentApplier.fill(
            parsed: nil,
            kind: .assicurazione,
            form: form,
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(fill.values == form)
        #expect(fill.filledFields.isEmpty)
        #expect(!fill.foundAnything)
    }

    @Test("Road tax receipt proposes next year's due date in the registration month")
    func roadTaxReceiptProposesNextDue() throws {
        let registration = try Self.makeDate(year: 2022, month: 11, day: 10)
        let suggested = try Self.makeDate(year: 2026, month: 11, day: 30)
        let fill = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2026, month: 12, day: 20)),
            kind: .bollo,
            form: Self.emptyForm(expiry: suggested),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: registration,
            language: .it,
            calendar: Self.utcCalendar
        )
        let next = try Self.makeDate(year: 2027, month: 11, day: 30)
        #expect(fill.values.expiryDate == next)
        #expect(fill.roadTaxOutcome?.settledDueDate == suggested)
        #expect(fill.values.cost == 187.45)
        #expect(fill.values.providerName == "")
        #expect(fill.values.policyNumber == "")
        #expect(fill.values.notes.hasPrefix("Pagato il "))
        #expect(fill.filledFields == [.expiryDate, .cost, .notes])
        #expect(!fill.isOlderThanRecorded)
        #expect(!fill.roadTaxDueMonthUnknown)
    }

    @Test("Registration month wins over a saved road tax entry in another month")
    func registrationMonthWins() throws {
        let registration = try Self.makeDate(year: 2022, month: 11, day: 10)
        let recordedInMarch = try Self.makeDate(year: 2026, month: 3, day: 31)
        let fill = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2026, month: 11, day: 20)),
            kind: .bollo,
            form: Self.emptyForm(expiry: recordedInMarch),
            userEdited: [],
            recordedExpiryDate: recordedInMarch,
            registrationDate: registration,
            language: .en,
            calendar: Self.utcCalendar
        )
        let next = try Self.makeDate(year: 2027, month: 11, day: 30)
        #expect(fill.values.expiryDate == next)
        #expect(!fill.isOlderThanRecorded)
    }

    @Test("Old road tax receipt against a saved entry is flagged as older")
    func olderRoadTaxReceiptIsFlagged() throws {
        let registration = try Self.makeDate(year: 2022, month: 11, day: 10)
        let recorded = try Self.makeDate(year: 2027, month: 11, day: 30)
        let fill = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2025, month: 12, day: 10)),
            kind: .bollo,
            form: Self.emptyForm(expiry: recorded),
            userEdited: [],
            recordedExpiryDate: recorded,
            registrationDate: registration,
            language: .en,
            calendar: Self.utcCalendar
        )
        let settled = try Self.makeDate(year: 2025, month: 11, day: 30)
        #expect(fill.isOlderThanRecorded)
        #expect(fill.documentDate == settled)
    }

    @Test("Without a saved entry an older receipt never moves the suggested date backwards")
    func noBackwardMoveWithoutRecord() throws {
        let registration = try Self.makeDate(year: 2022, month: 11, day: 10)
        let suggested = try Self.makeDate(year: 2026, month: 11, day: 30)
        let sameYear = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2025, month: 11, day: 20)),
            kind: .bollo,
            form: Self.emptyForm(expiry: suggested),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: registration,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(sameYear.values.expiryDate == suggested)
        #expect(sameYear.filledFields.contains(.expiryDate))

        let olderYear = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2024, month: 11, day: 20)),
            kind: .bollo,
            form: Self.emptyForm(expiry: suggested),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: registration,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(olderYear.values.expiryDate == suggested)
        #expect(!olderYear.filledFields.contains(.expiryDate))
        #expect(!olderYear.isOlderThanRecorded)
    }

    @Test("Road tax without registration date and saved entry keeps the date and asks for the registration date")
    func roadTaxDueMonthUnknown() throws {
        let suggested = try Self.makeDate(year: 2027, month: 12, day: 5)
        let fill = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2026, month: 11, day: 20)),
            kind: .bollo,
            form: Self.emptyForm(expiry: suggested),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(fill.roadTaxDueMonthUnknown)
        #expect(fill.roadTaxOutcome == nil)
        #expect(fill.values.expiryDate == suggested)
        #expect(fill.values.cost == 187.45)
    }

    @Test("A road tax date typed by the user is kept; the outcome is still reported")
    func roadTaxUserEditedDate() throws {
        let registration = try Self.makeDate(year: 2022, month: 11, day: 10)
        let typed = try Self.makeDate(year: 2027, month: 11, day: 30)
        let fill = DeadlineDocumentApplier.fill(
            parsed: Self.receipt(paidOn: try Self.makeDate(year: 2026, month: 11, day: 20)),
            kind: .bollo,
            form: Self.emptyForm(expiry: typed),
            userEdited: [.expiryDate],
            recordedExpiryDate: nil,
            registrationDate: registration,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(fill.values.expiryDate == typed)
        #expect(!fill.filledFields.contains(.expiryDate))
        #expect(fill.roadTaxOutcome != nil)
    }

    @Test("Archive only keeps the saved values and attachment and adds the document to the history")
    @MainActor
    func archiveOnlyKeepsCurrentData() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext
        let recorded = try Self.makeDate(year: 2027, month: 11, day: 30)
        let deadline = DocumentDeadline(
            kind: .bollo,
            title: "Road Tax",
            expiryDate: recorded,
            estimatedCost: 180,
            documentAttachmentPath: "documents/current.pdf"
        )
        context.insert(deadline)
        let settled = try Self.makeDate(year: 2025, month: 11, day: 30)
        deadline.archiveOnly(ArchivedDeadlineDocument(documentPath: "documents/old.pdf", expiryDate: settled, cost: 170))
        #expect(deadline.expiryDate == recorded)
        #expect(deadline.estimatedCost == 180)
        #expect(deadline.documentAttachmentPath == "documents/current.pdf")
        #expect(deadline.archivedDocuments.count == 1)
        #expect(deadline.archivedDocuments.first?.documentPath == "documents/old.pdf")
        #expect(deadline.archivedDocuments.first?.expiryDate == settled)
        #expect(deadline.archivedDocuments.first?.cost == 170)
    }

    @Test("F9: the same agency and payment read in another language are not added again")
    func notesNotDuplicatedAcrossLanguages() throws {
        let expiry = try Self.makeDate(year: 2027, month: 12, day: 5)
        let italian = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: Self.emptyForm(expiry: expiry),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .it,
            calendar: Self.utcCalendar
        )
        var form = Self.emptyForm(expiry: expiry)
        form.notes = italian.values.notes
        let english = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: form,
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(italian.values.notes.hasPrefix("Agenzia: AGENZIA TEST SRL\nPagato il "))
        #expect(english.values.notes == italian.values.notes)
        #expect(!english.filledFields.contains(.notes))
    }

    @Test("F9: a different payment is appended, earlier lines stay, typed notes are kept as typed")
    func notesKeepHistoryAndTypedText() throws {
        let expiry = try Self.makeDate(year: 2027, month: 12, day: 5)
        var form = Self.emptyForm(expiry: expiry)
        form.notes = "  Own note  "
        let first = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: form,
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .it,
            calendar: Self.utcCalendar
        )
        #expect(first.values.notes.hasPrefix("  Own note  \nAgenzia: AGENZIA TEST SRL\nPagato il "))

        var renewal = try Self.insuranceDocument()
        renewal.paymentDate = try Self.makeDate(year: 2026, month: 11, day: 20)
        var secondForm = Self.emptyForm(expiry: expiry)
        secondForm.notes = first.values.notes
        let second = DeadlineDocumentApplier.fill(
            parsed: renewal,
            kind: .assicurazione,
            form: secondForm,
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(second.values.notes.hasPrefix(first.values.notes + "\nPaid on "))
        #expect(!second.values.notes.contains("Agency:"))
        #expect(second.filledFields.contains(.notes))

        var endsWithNewline = Self.emptyForm(expiry: expiry)
        endsWithNewline.notes = "Own note\n"
        let third = DeadlineDocumentApplier.fill(
            parsed: try Self.insuranceDocument(),
            kind: .assicurazione,
            form: endsWithNewline,
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(third.values.notes.hasPrefix("Own note\nAgency: AGENZIA TEST SRL\nPaid on "))
    }

    @Test("F11: feedback says nothing changed when values were read but every target field was typed")
    func feedbackSummary() throws {
        let expiry = try Self.makeDate(year: 2027, month: 12, day: 5)
        let receiptWithoutDate = ParsedDeadlineDocument(
            expiryDate: nil,
            cost: 187.45,
            providerName: nil,
            policyOrContractNumber: nil,
            paymentDate: nil,
            intermediaryName: nil
        )
        var typedForm = Self.emptyForm(expiry: expiry)
        typedForm.cost = 190
        let typed = DeadlineDocumentApplier.fill(
            parsed: receiptWithoutDate,
            kind: .bollo,
            form: typedForm,
            userEdited: [.cost],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(DocumentReadFeedback(fill: typed).summary == .nothingChanged)

        let filled = DeadlineDocumentApplier.fill(
            parsed: receiptWithoutDate,
            kind: .bollo,
            form: Self.emptyForm(expiry: expiry),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(DocumentReadFeedback(fill: filled).summary == .filled(1))

        let nothing = DeadlineDocumentApplier.fill(
            parsed: nil,
            kind: .bollo,
            form: Self.emptyForm(expiry: expiry),
            userEdited: [],
            recordedExpiryDate: nil,
            registrationDate: nil,
            language: .en,
            calendar: Self.utcCalendar
        )
        #expect(DocumentReadFeedback(fill: nothing).summary == .nothingFound)
    }
}
