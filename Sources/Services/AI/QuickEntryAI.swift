import Foundation

/// Orchestrates bilingual (EN/IT) natural-language service-log parsing via `LocalAIServiceProviding`
/// and maps `QuickEntryParsedData` into deterministic `ServiceLogAIPrefill` payloads.
struct QuickEntryAI: Sendable {
    private let aiService: any LocalAIServiceProviding
    private let aiTimeout: Duration
    private let aiGate: OnDeviceAIGate

    /// Creates a quick-entry AI orchestrator backed by the provided `LocalAIServiceProviding`.
    /// `aiTimeout` and `aiGate` are injectable for tests; the app uses 20 s and the Quick Entry's own gate.
    init(
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        aiTimeout: Duration = OnDeviceAIRequest.defaultTimeout,
        aiGate: OnDeviceAIGate = .quickEntry
    ) {
        self.aiService = aiService
        self.aiTimeout = aiTimeout
        self.aiGate = aiGate
    }

    /// Returns current on-device Apple Intelligence availability status.
    func availability() -> AIAvailabilityStatus {
        aiService.availability()
    }

    /// Validates user text, enforces availability, invokes on-device quick-entry parsing,
    /// and applies deterministic post-processing into `ServiceLogAIPrefill`.
    func parse(
        text: String,
        vehicleContext: AIVehicleContext,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async throws -> ServiceLogAIPrefill {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIServiceError.emptyInput
        }

        if case .unavailable(let reason) = aiService.availability() {
            throw AIServiceError.unavailable(reason)
        }

        let service = aiService
        let parsed = try await OnDeviceAIRequest.perform(timeout: aiTimeout, gate: aiGate) {
            try await service.parseQuickEntry(
                text: trimmed,
                vehicleContext: vehicleContext,
                language: language
            )
        }

        return Self.makePrefill(
            from: parsed,
            originalText: trimmed,
            vehicleContext: vehicleContext,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Deterministically post-processes `QuickEntryParsedData` into `ServiceLogAIPrefill`
    /// with date resolution, clamped numeric fields, category scoping, and component matching.
    static func makePrefill(
        from parsed: QuickEntryParsedData,
        originalText: String,
        vehicleContext: AIVehicleContext,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ServiceLogAIPrefill {
        let parsedDate = AIParsingHelpers.parseDate(
            parsed.isoDate,
            referenceDate: referenceDate,
            calendar: calendar
        )
        let sanitizedCounter = sanitizedCounterValue(parsed.counterAtService)
        let resolvedCosts = AIParsingHelpers.resolveCostFields(
            partsCost: parsed.partsCost,
            laborCost: parsed.laborCost,
            totalCost: parsed.totalCost
        )

        let suggestsComponents = ServiceLogEngine.suggestsComponents(parsed.category ?? .ordinary)
        let matchedComponentIDs: [UUID] = suggestsComponents
            ? AIParsingHelpers.matchComponentIDs(
                from: parsed.matchedComponentNames,
                searchFallbackText: originalText,
                in: vehicleContext.components
            )
            : []

        let isUnexpectedRepair = parsed.category == .unexpectedRepair
        let symptomDescription = isUnexpectedRepair
            ? AIParsingHelpers.sanitizedOptionalText(parsed.symptomDescription)
            : nil
        let downtimeDays: Int?
        if isUnexpectedRepair, let rawDowntime = parsed.downtimeDays {
            downtimeDays = min(max(rawDowntime, 0), 365)
        } else {
            downtimeDays = nil
        }

        let isWarranty = parsed.category == .warranty
        let warrantyType: WarrantyClaimType? = isWarranty ? parsed.warrantyType : nil
        let claimNumber: String? = isWarranty
            ? AIParsingHelpers.sanitizedOptionalText(parsed.claimNumber)
            : nil
        let coveredValueEstimate: Double? = isWarranty
            ? AIParsingHelpers.sanitizedCost(parsed.coveredValueEstimate)
            : nil

        let notes = AIParsingHelpers.sanitizedOptionalText(parsed.notes)
            ?? AIParsingHelpers.sanitizedOptionalText(originalText)

        return ServiceLogAIPrefill(
            category: parsed.category,
            title: AIParsingHelpers.sanitizedOptionalText(parsed.title),
            date: parsedDate,
            counterAtService: sanitizedCounter,
            performedBy: parsed.performedBy,
            workshopName: AIParsingHelpers.sanitizedOptionalText(parsed.workshopName),
            partsCost: resolvedCosts.parts,
            laborCost: resolvedCosts.labor,
            totalCostOverride: resolvedCosts.totalOverride,
            matchedComponentIDs: matchedComponentIDs,
            symptomDescription: symptomDescription,
            downtimeDays: downtimeDays,
            warrantyType: warrantyType,
            claimNumber: claimNumber,
            coveredValueEstimate: coveredValueEstimate,
            notes: notes,
            attachmentPaths: []
        )
    }

    private static func sanitizedCounterValue(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else {
            return nil
        }
        return value == 0 ? 0 : value
    }
}
