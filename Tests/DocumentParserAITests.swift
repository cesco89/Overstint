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
}
