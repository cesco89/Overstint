import Foundation
import Synchronization
import Testing
import UIKit
@testable import Overstint

private struct MockDocumentAIService: LocalAIServiceProviding {
    let available: Bool
    let registrationResult: ParsedRegistrationDocument?
    let deadlineResult: ParsedDeadlineDocument?

    func availability() -> AIAvailabilityStatus {
        available ? .available : .unavailable(.modelNotReady)
    }

    func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
        ""
    }

    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
        SetupAdvisorPlan()
    }

    func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
        []
    }

    func parsePaddockSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionNoteParsedData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        guard let registrationResult else {
            throw AIServiceError.unavailable(.modelNotReady)
        }
        return registrationResult
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        guard let deadlineResult else {
            throw AIServiceError.unavailable(.modelNotReady)
        }
        return deadlineResult
    }
}

/// Never answers and ignores cancellation, like a stuck on-device model.
private struct NeverReturningAIService: LocalAIServiceProviding {
    func availability() -> AIAvailabilityStatus {
        .available
    }

    func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
        ""
    }

    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
        SetupAdvisorPlan()
    }

    func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        await withUnsafeContinuation { (_: UnsafeContinuation<ParsedRegistrationDocument, Never>) in }
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        await withUnsafeContinuation { (_: UnsafeContinuation<ParsedDeadlineDocument, Never>) in }
    }
}

/// Available AI that counts document calls.
private final class SpyDocumentAIService: LocalAIServiceProviding {
    private let calls = Mutex(0)
    let deadlineResult: ParsedDeadlineDocument?

    init(deadlineResult: ParsedDeadlineDocument? = nil) {
        self.deadlineResult = deadlineResult
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func availability() -> AIAvailabilityStatus {
        .available
    }

    func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
        ""
    }

    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
        SetupAdvisorPlan()
    }

    func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData {
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        calls.withLock { $0 += 1 }
        throw AIServiceError.unavailable(.modelNotReady)
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        calls.withLock { $0 += 1 }
        guard let deadlineResult else {
            throw AIServiceError.unavailable(.modelNotReady)
        }
        return deadlineResult
    }
}

@Suite("DocumentParserAI")
struct DocumentParserAITests {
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

    private static let fixtureA = """
    REPUBBLICA ITALIANA
    (A) XX000XX
    (B) 01.02.2020
    (C.1.1) TESTCOGNOME
    (C.1.2) TESTNOME
    15.06.1980
    (I) 10.03.2021
    (D.1) BRAND
    (D.3) BRAND MODEL X
    (E) ZZZ00000000000000
    (V.9) 134/2014/UE
    """

    private static let insuranceFixture = """
    Il contraente ha pagato il premio relativo al presente certificato il 14/03/2026 ore 10:30
    This Card has been issued by:
    TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.
    SINTESI QUIETANZA E PROSPETTO DEI PREMI
    Polizza n°: 1234567890 Agenzia: AGENZIA TEST SRL
    Rata dal : 15/03/2026 Al : 15/03/2027 Scad. Contratto: 15/03/2027 Fraz.: ANNUALE
    Valore veicolo: 12.000,00 Premio netto RCA: 250,00
    Premio lordo: 343,63 Premio dovuto alla firma: 343,63
    """

    private static let bankReceiptFixture = """
    RICEVUTA
    TESTCITTA, 19/03/2026
    A DEBITO (Euro) A CREDITO (Euro) VALUTA DESCRIZIONE
    -187,45 20/03/2026 PAG. UTENZE VARIE - BOLLO
    21.03.2026 Pagina 1 di 1
    """

    private static func referenceDate() throws -> Date {
        try makeDate(year: 2026, month: 12, day: 5)
    }

    private static func makeTextPDF(lines: [String]) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        return renderer.pdfData { context in
            context.beginPage()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIColor.black
            ]
            for (index, line) in lines.enumerated() {
                NSAttributedString(string: line, attributes: attributes)
                    .draw(at: CGPoint(x: 40, y: 40 + CGFloat(index) * 20))
            }
        }
    }

    @Test("Unavailable Apple Intelligence returns nil without blocking manual entry")
    func unavailableAIReturnsNil() async {
        let mock = MockDocumentAIService(
            available: false,
            registrationResult: nil,
            deadlineResult: nil
        )
        let sampleData = Data("Fake PDF bytes".utf8)

        let reg = await DocumentParserAI.parseRegistration(
            data: sampleData,
            isPDF: false,
            aiService: mock,
            language: .it
        )
        let deadline = await DocumentParserAI.parseDeadline(
            data: sampleData,
            isPDF: false,
            kind: .assicurazione,
            aiService: mock,
            language: .it
        )

        #expect(reg == nil)
        #expect(deadline == nil)
    }

    @Test("Registration parsing works without Apple Intelligence via field markers")
    func registrationParsesWithoutAI() async throws {
        let mock = MockDocumentAIService(
            available: false,
            registrationResult: nil,
            deadlineResult: nil
        )

        let parsed = await DocumentParserAI.parseRegistration(
            ocrText: Self.fixtureA,
            aiService: mock,
            language: .it,
            referenceDate: try Self.makeDate(year: 2026, month: 12, day: 5),
            calendar: Self.utcCalendar
        )
        let result = try #require(parsed)
        let expectedDate = try Self.makeDate(year: 2020, month: 2, day: 1)

        #expect(result.registrationDate == expectedDate)
        #expect(result.year == 2020)
        #expect(result.brand == "BRAND")
        #expect(result.model == "MODEL X")
    }

    @Test("Deterministic (B) date wins over the AI date")
    func deterministicDateWinsOverAI() async throws {
        let mock = MockDocumentAIService(
            available: true,
            registrationResult: ParsedRegistrationDocument(
                brand: "BRAND",
                model: "MODEL X",
                year: 1980,
                licensePlate: "XX000XX",
                vin: nil,
                registrationDate: try Self.makeDate(year: 1980, month: 6, day: 15)
            ),
            deadlineResult: nil
        )

        let parsed = await DocumentParserAI.parseRegistration(
            ocrText: Self.fixtureA,
            aiService: mock,
            language: .it,
            referenceDate: try Self.makeDate(year: 2026, month: 12, day: 5),
            calendar: Self.utcCalendar,
            aiGate: DocumentAIGate()
        )
        let result = try #require(parsed)
        let expectedDate = try Self.makeDate(year: 2020, month: 2, day: 1)

        #expect(result.registrationDate == expectedDate)
        #expect(result.year == 2020)
    }

    @Test("Empty OCR text returns nil")
    func emptyTextReturnsNil() async {
        let mock = MockDocumentAIService(
            available: false,
            registrationResult: nil,
            deadlineResult: nil
        )

        let parsed = await DocumentParserAI.parseRegistration(
            ocrText: "   \n ",
            aiService: mock,
            language: .it
        )

        #expect(parsed == nil)
    }

    @Test("Insurance is read without Apple Intelligence")
    func insuranceWithoutAI() async throws {
        let mock = MockDocumentAIService(available: false, registrationResult: nil, deadlineResult: nil)
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: Self.insuranceFixture,
            kind: .assicurazione,
            aiService: mock,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar
        )
        let result = try #require(parsed)
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        let paid = try Self.makeDate(year: 2026, month: 3, day: 14)
        #expect(result.expiryDate == expiry)
        #expect(result.cost == 343.63)
        #expect(result.providerName == "TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.")
        #expect(result.policyOrContractNumber == "1234567890")
        #expect(result.intermediaryName == "AGENZIA TEST SRL")
        #expect(result.paymentDate == paid)
    }

    @Test("Deterministic insurance values win over a disagreeing AI")
    func deterministicWinsOverAI() async throws {
        let wrongAI = ParsedDeadlineDocument(
            expiryDate: try Self.makeDate(year: 2026, month: 3, day: 15),
            cost: 12_000,
            providerName: "AGENZIA TEST SRL",
            policyOrContractNumber: "0000ABCD",
            paymentDate: nil,
            intermediaryName: nil
        )
        let mock = MockDocumentAIService(available: true, registrationResult: nil, deadlineResult: wrongAI)
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: Self.insuranceFixture,
            kind: .assicurazione,
            aiService: mock,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar
        )
        let result = try #require(parsed)
        let expiry = try Self.makeDate(year: 2027, month: 3, day: 15)
        #expect(result.expiryDate == expiry)
        #expect(result.cost == 343.63)
        #expect(result.providerName == "TESTASSICURAZIONI COMPAGNIA DI ASSICURAZIONI S.p.A.")
        #expect(result.policyOrContractNumber == "1234567890")
    }

    @Test("AI fills missing insurance fields; agency as provider, implausible premium and future payment are rejected")
    func aiFillsGapsWithSanityChecks() async throws {
        let helpfulAI = ParsedDeadlineDocument(
            expiryDate: try Self.makeDate(year: 2027, month: 3, day: 15),
            cost: 343.63,
            providerName: "TESTASSICURAZIONI S.p.A.",
            policyOrContractNumber: "9999999999",
            paymentDate: try Self.makeDate(year: 2026, month: 3, day: 14),
            intermediaryName: "AGENZIA TEST SRL"
        )
        let filled = await DocumentParserAI.parseDeadline(
            ocrText: "Polizza n°: 1234567890",
            kind: .assicurazione,
            aiService: MockDocumentAIService(available: true, registrationResult: nil, deadlineResult: helpfulAI),
            language: .en,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiGate: DocumentAIGate()
        )
        let result = try #require(filled)
        #expect(result.policyOrContractNumber == "1234567890")
        #expect(result.providerName == "TESTASSICURAZIONI S.p.A.")
        #expect(result.cost == 343.63)
        #expect(result.intermediaryName == "AGENZIA TEST SRL")

        let riskyAI = ParsedDeadlineDocument(
            expiryDate: nil,
            cost: 25_000,
            providerName: "AGENZIA TEST SRL",
            policyOrContractNumber: nil,
            paymentDate: try Self.makeDate(year: 2027, month: 1, day: 10),
            intermediaryName: nil
        )
        let rejected = await DocumentParserAI.parseDeadline(
            ocrText: "Polizza n°: 1234567890",
            kind: .assicurazione,
            aiService: MockDocumentAIService(available: true, registrationResult: nil, deadlineResult: riskyAI),
            language: .en,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiGate: DocumentAIGate()
        )
        let kept = try #require(rejected)
        #expect(kept.policyOrContractNumber == "1234567890")
        #expect(kept.cost == nil)
        #expect(kept.providerName == nil)
        #expect(kept.paymentDate == nil)
    }

    @Test("Road tax receipt gives payment date and amount only, never an AI expiry or provider")
    func roadTaxReceiptOnlyPaymentAndAmount() async throws {
        let aiWithExpiry = ParsedDeadlineDocument(
            expiryDate: try Self.makeDate(year: 2027, month: 3, day: 31),
            cost: 187.45,
            providerName: "BANCA TEST",
            policyOrContractNumber: "000012345678",
            paymentDate: nil,
            intermediaryName: nil
        )
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: Self.bankReceiptFixture,
            kind: .bollo,
            aiService: MockDocumentAIService(available: true, registrationResult: nil, deadlineResult: aiWithExpiry),
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar
        )
        let result = try #require(parsed)
        let paid = try Self.makeDate(year: 2026, month: 3, day: 20)
        #expect(result.paymentDate == paid)
        #expect(result.cost == 187.45)
        #expect(result.expiryDate == nil)
        #expect(result.providerName == nil)
        #expect(result.policyOrContractNumber == nil)
    }

    @Test("Other kinds and unrecognized text return nil")
    func otherKindsAndNoiseReturnNil() async throws {
        let mock = MockDocumentAIService(available: false, registrationResult: nil, deadlineResult: nil)
        let inspection = await DocumentParserAI.parseDeadline(
            ocrText: Self.insuranceFixture,
            kind: .revisione,
            aiService: mock,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar
        )
        let noise = await DocumentParserAI.parseDeadline(
            ocrText: "lorem ipsum dolor sit amet",
            kind: .bollo,
            aiService: mock,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar
        )
        #expect(inspection == nil)
        #expect(noise == nil)
    }

    @Test("PDF with embedded text is read end to end without Apple Intelligence")
    func insurancePDFEndToEnd() async throws {
        let pdf = Self.makeTextPDF(lines: [
            "SINTESI QUIETANZA E PROSPETTO DEI PREMI",
            "Polizza n°: 1234567890",
            "Agenzia: AGENZIA TEST SRL",
            "Scad. Contratto: 15/03/2027",
            "Premio dovuto alla firma: 343,63"
        ])
        let parsed = await DocumentParserAI.parseDeadline(
            data: pdf,
            isPDF: true,
            kind: .assicurazione,
            aiService: MockDocumentAIService(available: false, registrationResult: nil, deadlineResult: nil),
            language: .it
        )
        let result = try #require(parsed)
        #expect(result.policyOrContractNumber == "1234567890")
        #expect(result.cost == 343.63)
        #expect(result.intermediaryName == "AGENZIA TEST SRL")
    }

    @Test("Insurance: the AI is not called when the rules found all essential fields")
    func insuranceRulesSufficeSkipsAI() async throws {
        let spy = SpyDocumentAIService()
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: Self.insuranceFixture,
            kind: .assicurazione,
            aiService: spy,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiGate: DocumentAIGate()
        )
        let result = try #require(parsed)
        #expect(spy.callCount == 0)
        #expect(result.cost == 343.63)
        #expect(result.policyOrContractNumber == "1234567890")
    }

    @Test("Road tax: the AI is not called when the rules found amount and payment date")
    func roadTaxRulesSufficeSkipsAI() async throws {
        let spy = SpyDocumentAIService()
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: Self.bankReceiptFixture,
            kind: .bollo,
            aiService: spy,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiGate: DocumentAIGate()
        )
        let result = try #require(parsed)
        #expect(spy.callCount == 0)
        #expect(result.cost == 187.45)
    }

    @Test("Missing insurance fields: the AI is called once")
    func missingFieldsCallsAIOnce() async throws {
        let spy = SpyDocumentAIService()
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: "Polizza n°: 1234567890",
            kind: .assicurazione,
            aiService: spy,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiGate: DocumentAIGate()
        )
        let result = try #require(parsed)
        #expect(spy.callCount == 1)
        #expect(result.policyOrContractNumber == "1234567890")
    }

    @Test("A stuck AI that ignores cancellation: the insurance read returns the rule values at the timeout")
    func stuckAIReturnsRuleValues() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let parsed = await DocumentParserAI.parseDeadline(
            ocrText: "Polizza n°: 1234567890\nPremio dovuto alla firma: 343,63",
            kind: .assicurazione,
            aiService: NeverReturningAIService(),
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiTimeout: .milliseconds(200),
            aiGate: DocumentAIGate()
        )
        let result = try #require(parsed)
        #expect(start.duration(to: clock.now) < .seconds(5))
        #expect(result.policyOrContractNumber == "1234567890")
        #expect(result.cost == 343.63)
    }

    @Test("A stuck AI: the registration read returns the field-marker values at the timeout")
    func stuckAIRegistrationReturns() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let parsed = await DocumentParserAI.parseRegistration(
            ocrText: Self.fixtureA,
            aiService: NeverReturningAIService(),
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiTimeout: .milliseconds(200),
            aiGate: DocumentAIGate()
        )
        let result = try #require(parsed)
        let expectedDate = try Self.makeDate(year: 2020, month: 2, day: 1)
        #expect(start.duration(to: clock.now) < .seconds(5))
        #expect(result.registrationDate == expectedDate)
    }

    @Test("A stuck earlier request does not delay a later read")
    func stuckRequestDoesNotBlockLaterRead() async throws {
        let gate = DocumentAIGate()
        let first = await DocumentParserAI.parseDeadline(
            ocrText: "Polizza n°: 1234567890",
            kind: .assicurazione,
            aiService: NeverReturningAIService(),
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiTimeout: .milliseconds(200),
            aiGate: gate
        )
        #expect(first?.policyOrContractNumber == "1234567890")
        #expect(gate.isBusy)

        let spy = SpyDocumentAIService()
        let clock = ContinuousClock()
        let start = clock.now
        let second = await DocumentParserAI.parseDeadline(
            ocrText: "Premio dovuto alla firma: 343,63",
            kind: .assicurazione,
            aiService: spy,
            language: .it,
            referenceDate: try Self.referenceDate(),
            calendar: Self.utcCalendar,
            aiTimeout: .seconds(30),
            aiGate: gate
        )
        let result = try #require(second)
        #expect(start.duration(to: clock.now) < .seconds(5))
        #expect(spy.callCount == 0)
        #expect(result.cost == 343.63)
    }
}
