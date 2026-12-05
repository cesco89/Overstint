import Foundation
import Testing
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
            calendar: Self.utcCalendar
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
}
