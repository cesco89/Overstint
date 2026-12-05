import Foundation
import Testing
@testable import Overstint

private struct MockDocumentAIService: LocalAIServiceProviding {
    let available: Bool
    let registrationResult: ParsedRegistrationDocument?
    let deadlineResult: ParsedDeadlineDocument?

    var isAvailable: Bool { available }

    var availabilityStatus: LocalAIAvailabilityStatus {
        available ? .available : .unavailableModelNotReady
    }

    func suggestSetupPlan(for context: AIVehicleContext, language: AppLanguage) async throws -> [AISetupSuggestion] {
        []
    }

    func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData {
        throw LocalAIError.unavailable(.unavailableModelNotReady)
    }

    func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData {
        throw LocalAIError.unavailable(.unavailableModelNotReady)
    }

    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
        []
    }

    func parsePaddockSessionNote(
        noteText: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionParsedNote {
        throw LocalAIError.unavailable(.unavailableModelNotReady)
    }

    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
        throw LocalAIError.unavailable(.unavailableModelNotReady)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        guard let registrationResult else {
            throw LocalAIError.unavailable(.unavailableModelNotReady)
        }
        return registrationResult
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        guard let deadlineResult else {
            throw LocalAIError.unavailable(.unavailableModelNotReady)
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
            language: .italian
        )
        let deadline = await DocumentParserAI.parseDeadline(
            data: sampleData,
            isPDF: false,
            kind: .assicurazione,
            aiService: mock,
            language: .italian
        )

        #expect(reg == nil)
        #expect(deadline == nil)
    }
}
