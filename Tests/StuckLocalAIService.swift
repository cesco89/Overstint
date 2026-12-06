import Foundation
@testable import Overstint

/// Available on-device AI that never answers and ignores cancellation, like a stuck model.
/// Use it with a short `aiTimeout` and a fresh `OnDeviceAIGate()` per test: a request abandoned by this
/// mock keeps its gate until the gate's `staleAfter` passes, so never use a feature's static gate with it.
struct StuckLocalAIService: LocalAIServiceProviding {
    private static func never<T>() async -> T {
        await withUnsafeContinuation { (_: UnsafeContinuation<T, Never>) in }
    }

    func availability() -> AIAvailabilityStatus {
        .available
    }

    func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
        ""
    }

    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
        await Self.never()
    }

    func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData {
        await Self.never()
    }

    func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData {
        await Self.never()
    }

    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
        await Self.never()
    }

    func parsePaddockSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionNoteParsedData {
        await Self.never()
    }

    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
        await Self.never()
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        await Self.never()
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        await Self.never()
    }
}
