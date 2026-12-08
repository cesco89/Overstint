import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Reason why on-device Apple Intelligence is unavailable on the current device or environment.
enum AIUnavailabilityReason: String, Sendable, Hashable, CaseIterable {
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case frameworkUnavailable
    case unknown

    /// Localization key in `Localizable.xcstrings` describing this unavailability reason.
    var localizationKey: String {
        switch self {
        case .deviceNotEligible:
            "ai.unavailable.device_not_eligible"
        case .appleIntelligenceNotEnabled:
            "ai.unavailable.not_enabled"
        case .modelNotReady:
            "ai.unavailable.model_not_ready"
        case .frameworkUnavailable:
            "ai.unavailable.framework_unavailable"
        case .unknown:
            "ai.unavailable.unknown"
        }
    }
}

/// Runtime availability status of the on-device `FoundationModels` service.
enum AIAvailabilityStatus: Sendable, Hashable {
    case available
    case unavailable(AIUnavailabilityReason)

    /// Returns `true` when on-device Apple Intelligence is ready for inference.
    var isAvailable: Bool {
        if case .available = self {
            return true
        }
        return false
    }

    /// Returns the underlying unavailability reason, or `nil` when available.
    var unavailabilityReason: AIUnavailabilityReason? {
        if case .unavailable(let reason) = self {
            return reason
        }
        return nil
    }

    /// Localization key in `Localizable.xcstrings` summarizing this availability status.
    var localizationKey: String {
        switch self {
        case .available:
            "ai.available"
        case .unavailable(let reason):
            reason.localizationKey
        }
    }
}

/// Framework-agnostic errors thrown by `LocalAIServiceProviding`.
enum AIServiceError: Error, Sendable, Hashable {
    case unavailable(AIUnavailabilityReason)
    case emptyInput
    case contextWindowExceeded
    case guardrailViolation
    case refused
    case unsupportedLocale
    case decodingFailed
    case generationFailed(String)
    /// The on-device model did not answer within the time bound, or the feature's previous request still runs.
    case timedOut

    /// Underlying unavailability reason when the error is `.unavailable`, else `nil`.
    var unavailabilityReason: AIUnavailabilityReason? {
        if case .unavailable(let reason) = self {
            return reason
        }
        return nil
    }

    /// Localization key in `Localizable.xcstrings` for displaying this error gracefully in UI.
    var localizationKey: String {
        switch self {
        case .unavailable:
            "ai.error.unavailable"
        case .emptyInput:
            "ai.error.empty_input"
        case .contextWindowExceeded:
            "ai.error.context_window_exceeded"
        case .guardrailViolation:
            "ai.error.guardrail_violation"
        case .refused:
            "ai.error.refused"
        case .unsupportedLocale:
            "ai.error.unsupported_locale"
        case .decodingFailed:
            "ai.error.decoding_failed"
        case .generationFailed:
            "ai.error.generation_failed"
        case .timedOut:
            "ai.error.timed_out"
        }
    }
}

/// Pure `Sendable` snapshot of a `MaintenanceComponent` safe to pass across concurrency boundaries.
struct AIComponentContext: Identifiable, Sendable, Hashable {
    let id: UUID
    let name: String
    let category: ComponentCategory
    let isActive: Bool
    let isPaused: Bool

    init(
        id: UUID = UUID(),
        name: String,
        category: ComponentCategory,
        isActive: Bool = true,
        isPaused: Bool = false
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.isActive = isActive
        self.isPaused = isPaused
    }
}

/// Pure `Sendable` snapshot of a `Vehicle` safe to pass into on-device AI workflows.
struct AIVehicleContext: Sendable, Hashable {
    let id: UUID
    let name: String
    let vehicleType: VehicleType
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let brand: String
    let model: String
    let year: Int
    let currentCounter: Double
    let components: [AIComponentContext]

    init(
        id: UUID = UUID(),
        name: String,
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode = .roadOnly,
        usageUnit: UsageUnit = .kilometers,
        brand: String = "",
        model: String = "",
        year: Int = 2024,
        currentCounter: Double = 0,
        components: [AIComponentContext] = []
    ) {
        self.id = id
        self.name = name
        self.vehicleType = vehicleType
        self.trackUsageMode = trackUsageMode
        self.usageUnit = usageUnit
        self.brand = brand
        self.model = model
        self.year = year
        self.currentCounter = currentCounter
        self.components = components
    }

    /// Extracts pure `Sendable` values from a SwiftData `Vehicle` on `@MainActor`.
    @MainActor
    init(vehicle: Vehicle) {
        self.id = vehicle.id
        self.name = vehicle.name
        self.vehicleType = vehicle.type
        self.trackUsageMode = vehicle.trackUsageMode
        self.usageUnit = vehicle.usageUnit
        self.brand = vehicle.brand
        self.model = vehicle.model
        self.year = vehicle.year
        self.currentCounter = vehicle.currentCounter
        self.components = vehicle.components.map { component in
            AIComponentContext(
                id: component.id,
                name: component.name,
                category: component.category,
                isActive: component.isActive,
                isPaused: component.isPaused
            )
        }
    }
}

/// Input parameters for generating a tailored vehicle maintenance plan during onboarding.
struct SetupAdvisorRequest: Sendable, Hashable {
    let vehicleType: VehicleType
    let trackUsageMode: TrackUsageMode
    let usageUnit: UsageUnit
    let brand: String
    let model: String
    let year: Int
    let currentCounter: Double
    let language: AppLanguage

    init(
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        brand: String,
        model: String,
        year: Int,
        currentCounter: Double = 0,
        language: AppLanguage = .en
    ) {
        self.vehicleType = vehicleType
        self.trackUsageMode = trackUsageMode
        self.usageUnit = usageUnit
        self.brand = brand
        self.model = model
        self.year = year
        self.currentCounter = currentCounter
        self.language = language
    }
}

/// Structured maintenance interval suggestions returned by `LocalAIServiceProviding.suggestMaintenancePlan(_:)`.
struct SetupAdvisorPlan: Sendable, Hashable {
    let serviceIntervalUsage: Double?
    let serviceIntervalMonths: Int?
    let brakePadsFrontUsage: Double?
    let brakePadsRearUsage: Double?
    let tiresUsage: Double?
    let tiresMonths: Int?
    let serviceTrackMultiplier: Double?
    let brakePadsTrackMultiplier: Double?
    let tiresTrackMultiplier: Double?
    let keyChecks: [String]
    let rationale: String?

    init(
        serviceIntervalUsage: Double? = nil,
        serviceIntervalMonths: Int? = nil,
        brakePadsFrontUsage: Double? = nil,
        brakePadsRearUsage: Double? = nil,
        tiresUsage: Double? = nil,
        tiresMonths: Int? = nil,
        serviceTrackMultiplier: Double? = nil,
        brakePadsTrackMultiplier: Double? = nil,
        tiresTrackMultiplier: Double? = nil,
        keyChecks: [String] = [],
        rationale: String? = nil
    ) {
        self.serviceIntervalUsage = serviceIntervalUsage
        self.serviceIntervalMonths = serviceIntervalMonths
        self.brakePadsFrontUsage = brakePadsFrontUsage
        self.brakePadsRearUsage = brakePadsRearUsage
        self.tiresUsage = tiresUsage
        self.tiresMonths = tiresMonths
        self.serviceTrackMultiplier = serviceTrackMultiplier
        self.brakePadsTrackMultiplier = brakePadsTrackMultiplier
        self.tiresTrackMultiplier = tiresTrackMultiplier
        self.keyChecks = keyChecks
        self.rationale = rationale
    }
}

/// Structured fields extracted from invoice OCR text by `LocalAIServiceProviding.parseInvoice(...)`.
struct ParsedInvoiceData: Sendable, Hashable {
    let category: ServiceCategory?
    let title: String?
    let isoDate: String?
    let counterAtService: Double?
    let performedBy: PerformerType?
    let workshopName: String?
    let partsCost: Double?
    let laborCost: Double?
    let totalCost: Double?
    let matchedComponentNames: [String]
    let symptomDescription: String?
    let claimNumber: String?
    let notes: String?

    init(
        category: ServiceCategory? = nil,
        title: String? = nil,
        isoDate: String? = nil,
        counterAtService: Double? = nil,
        performedBy: PerformerType? = nil,
        workshopName: String? = nil,
        partsCost: Double? = nil,
        laborCost: Double? = nil,
        totalCost: Double? = nil,
        matchedComponentNames: [String] = [],
        symptomDescription: String? = nil,
        claimNumber: String? = nil,
        notes: String? = nil
    ) {
        self.category = category
        self.title = title
        self.isoDate = isoDate
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        self.totalCost = totalCost
        self.matchedComponentNames = matchedComponentNames
        self.symptomDescription = symptomDescription
        self.claimNumber = claimNumber
        self.notes = notes
    }
}

/// Structured fields extracted from natural-language quick entry text.
struct QuickEntryParsedData: Sendable, Hashable {
    let category: ServiceCategory?
    let title: String?
    let isoDate: String?
    let counterAtService: Double?
    let performedBy: PerformerType?
    let workshopName: String?
    let partsCost: Double?
    let laborCost: Double?
    let totalCost: Double?
    let matchedComponentNames: [String]
    let symptomDescription: String?
    let downtimeDays: Int?
    let warrantyType: WarrantyClaimType?
    let claimNumber: String?
    let coveredValueEstimate: Double?
    let notes: String?

    init(
        category: ServiceCategory? = nil,
        title: String? = nil,
        isoDate: String? = nil,
        counterAtService: Double? = nil,
        performedBy: PerformerType? = nil,
        workshopName: String? = nil,
        partsCost: Double? = nil,
        laborCost: Double? = nil,
        totalCost: Double? = nil,
        matchedComponentNames: [String] = [],
        symptomDescription: String? = nil,
        downtimeDays: Int? = nil,
        warrantyType: WarrantyClaimType? = nil,
        claimNumber: String? = nil,
        coveredValueEstimate: Double? = nil,
        notes: String? = nil
    ) {
        self.category = category
        self.title = title
        self.isoDate = isoDate
        self.counterAtService = counterAtService
        self.performedBy = performedBy
        self.workshopName = workshopName
        self.partsCost = partsCost
        self.laborCost = laborCost
        self.totalCost = totalCost
        self.matchedComponentNames = matchedComponentNames
        self.symptomDescription = symptomDescription
        self.downtimeDays = downtimeDays
        self.warrantyType = warrantyType
        self.claimNumber = claimNumber
        self.coveredValueEstimate = coveredValueEstimate
        self.notes = notes
    }
}

/// Aggregated garage spend and maintenance context passed to on-device Apple Intelligence for insights.
struct GarageInsightsInput: Sendable, Hashable {
    let periodLabel: String
    let vehicleCount: Int
    let filteredVehicleName: String?
    let currencyCode: String
    let totalSpend: Double
    let ordinarySpend: Double
    let unexpectedRepairSpend: Double
    let bureaucracySpend: Double
    let trackSeasonSpend: Double
    let estimatedSavings: Double
    let costPerUnitFormatted: String?
    let overdueComponentNames: [String]
    let upcomingComponentNames: [String]
    let language: AppLanguage

    init(
        periodLabel: String,
        vehicleCount: Int,
        filteredVehicleName: String? = nil,
        currencyCode: String = "EUR",
        totalSpend: Double,
        ordinarySpend: Double = 0,
        unexpectedRepairSpend: Double = 0,
        bureaucracySpend: Double = 0,
        trackSeasonSpend: Double = 0,
        estimatedSavings: Double = 0,
        costPerUnitFormatted: String? = nil,
        overdueComponentNames: [String] = [],
        upcomingComponentNames: [String] = [],
        language: AppLanguage = .en
    ) {
        self.periodLabel = periodLabel
        self.vehicleCount = vehicleCount
        self.filteredVehicleName = filteredVehicleName
        self.currencyCode = currencyCode
        self.totalSpend = totalSpend
        self.ordinarySpend = ordinarySpend
        self.unexpectedRepairSpend = unexpectedRepairSpend
        self.bureaucracySpend = bureaucracySpend
        self.trackSeasonSpend = trackSeasonSpend
        self.estimatedSavings = estimatedSavings
        self.costPerUnitFormatted = costPerUnitFormatted
        self.overdueComponentNames = overdueComponentNames
        self.upcomingComponentNames = upcomingComponentNames
        self.language = language
    }
}

/// Cached or freshly generated garage insights payload displayed on the Analytics screen.
struct GarageInsightsResult: Sendable, Hashable, Codable {
    let insights: [String]
    let generatedAt: Date
    let isAIGenerated: Bool
    let cacheKey: String

    init(
        insights: [String],
        generatedAt: Date,
        isAIGenerated: Bool,
        cacheKey: String
    ) {
        self.insights = insights
        self.generatedAt = generatedAt
        self.isAIGenerated = isAIGenerated
        self.cacheKey = cacheKey
    }
}

/// Structured fields extracted from a natural-language or dictated paddock session note.
struct PaddockSessionNoteParsedData: Sendable, Hashable {
    let frontPressureHot: Double?
    let rearPressureHot: Double?
    let frontPressureReturn: Double?
    let rearPressureReturn: Double?
    let pressureUnitToken: String?
    let bestLapText: String?
    let bestLapSeconds: Double?
    let riderFeedback: String?
    let setupDeltaNotes: String?

    init(
        frontPressureHot: Double? = nil,
        rearPressureHot: Double? = nil,
        frontPressureReturn: Double? = nil,
        rearPressureReturn: Double? = nil,
        pressureUnitToken: String? = nil,
        bestLapText: String? = nil,
        bestLapSeconds: Double? = nil,
        riderFeedback: String? = nil,
        setupDeltaNotes: String? = nil
    ) {
        self.frontPressureHot = frontPressureHot
        self.rearPressureHot = rearPressureHot
        self.frontPressureReturn = frontPressureReturn
        self.rearPressureReturn = rearPressureReturn
        self.pressureUnitToken = pressureUnitToken
        self.bestLapText = bestLapText
        self.bestLapSeconds = bestLapSeconds
        self.riderFeedback = riderFeedback
        self.setupDeltaNotes = setupDeltaNotes
    }
}

/// Pure `Sendable` telemetry and setup snapshot passed into pre-circuit briefing generation.
struct CircuitBriefingInput: Sendable, Hashable {
    let vehicleName: String
    let vehicleType: VehicleType
    let usageUnit: UsageUnit
    let circuitName: String
    let weatherCondition: TrackWeather
    let ambientTempC: Double?
    let trackTempC: Double?
    let pressureUnit: TrackEngine.PressureUnitPreference
    let temperatureUnit: TemperatureUnitPreference
    let activeSetupName: String?
    let activeSetupTargetsSummary: String?
    let previousCircuitSessionsCount: Int
    let bestCircuitLapSeconds: Double?
    let lastHotFrontBar: Double?
    let lastHotRearBar: Double?
    let lastReturnFrontBar: Double?
    let lastReturnRearBar: Double?
    let lastFeedbackNotes: String?
    let tireHeatCyclesSummary: String?
    let uncheckedPreTrackCount: Int
    let language: AppLanguage

    init(
        vehicleName: String,
        vehicleType: VehicleType = .motorcycle,
        usageUnit: UsageUnit = .kilometers,
        circuitName: String,
        weatherCondition: TrackWeather = .sunny,
        ambientTempC: Double? = nil,
        trackTempC: Double? = nil,
        pressureUnit: TrackEngine.PressureUnitPreference = .bar,
        temperatureUnit: TemperatureUnitPreference = .celsius,
        activeSetupName: String? = nil,
        activeSetupTargetsSummary: String? = nil,
        previousCircuitSessionsCount: Int = 0,
        bestCircuitLapSeconds: Double? = nil,
        lastHotFrontBar: Double? = nil,
        lastHotRearBar: Double? = nil,
        lastReturnFrontBar: Double? = nil,
        lastReturnRearBar: Double? = nil,
        lastFeedbackNotes: String? = nil,
        tireHeatCyclesSummary: String? = nil,
        uncheckedPreTrackCount: Int = 0,
        language: AppLanguage = .en
    ) {
        self.vehicleName = vehicleName
        self.vehicleType = vehicleType
        self.usageUnit = usageUnit
        self.circuitName = circuitName
        self.weatherCondition = weatherCondition
        self.ambientTempC = ambientTempC
        self.trackTempC = trackTempC
        self.pressureUnit = pressureUnit
        self.temperatureUnit = temperatureUnit
        self.activeSetupName = activeSetupName
        self.activeSetupTargetsSummary = activeSetupTargetsSummary
        self.previousCircuitSessionsCount = previousCircuitSessionsCount
        self.bestCircuitLapSeconds = bestCircuitLapSeconds
        self.lastHotFrontBar = lastHotFrontBar
        self.lastHotRearBar = lastHotRearBar
        self.lastReturnFrontBar = lastReturnFrontBar
        self.lastReturnRearBar = lastReturnRearBar
        self.lastFeedbackNotes = lastFeedbackNotes
        self.tireHeatCyclesSummary = tireHeatCyclesSummary
        self.uncheckedPreTrackCount = uncheckedPreTrackCount
        self.language = language
    }
}

/// Raw pre-circuit briefing payload returned by `LocalAIServiceProviding` or offline fallback.
struct CircuitBriefingGeneratedPayload: Sendable, Hashable {
    let summary: String
    let bulletPoints: [String]

    init(summary: String = "", bulletPoints: [String] = []) {
        self.summary = summary
        self.bulletPoints = bulletPoints
    }
}

/// Final pre-circuit briefing result displayed in the Track & Paddock UI.
struct CircuitBriefingResult: Sendable, Hashable, Codable {
    let summary: String
    let bulletPoints: [String]
    let isAIGenerated: Bool
    let generatedAt: Date

    init(
        summary: String,
        bulletPoints: [String],
        isAIGenerated: Bool,
        generatedAt: Date = .now
    ) {
        self.summary = summary
        self.bulletPoints = bulletPoints
        self.isAIGenerated = isAIGenerated
        self.generatedAt = generatedAt
    }
}

/// Protocol abstracting on-device Apple Intelligence generation for deterministic CI testing.
protocol LocalAIServiceProviding: Sendable {
    func availability() -> AIAvailabilityStatus
    func currentPromptLanguageInstruction(for language: AppLanguage) -> String
    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan
    func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData
    func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData
    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String]
    func parsePaddockSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionNoteParsedData
    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload
    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument
    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument
}

extension LocalAIServiceProviding {
    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
        throw AIServiceError.unavailable(.unknown)
    }

    func parsePaddockSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionNoteParsedData {
        throw AIServiceError.unavailable(.unknown)
    }

    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
        throw AIServiceError.unavailable(.unknown)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        throw AIServiceError.unavailable(.unknown)
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        throw AIServiceError.unavailable(.unknown)
    }
}

/// Conservative token-budget and bilingual prompt-instruction utilities keeping requests within Apple's 4,096-token window.
enum AIPromptBudget: Sendable {
    static let maxContextTokens = 4_096
    static let reservedInstructionAndOutputTokens = 1_500
    static let maxInputEstimatedTokens = maxContextTokens - reservedInstructionAndOutputTokens
    /// Output cap for document reading: the structured answer has at most 6 short fields.
    static let documentMaxResponseTokens = 300
    /// Output caps of the feature calls: a guard against a runaway generation, 1.6-2x a complete answer, so a
    /// correct answer is never cut. A cut answer cannot be decoded into its typed result: it fails as an error
    /// and the feature's fallback is used, never a partial value.
    static let setupAdvisorMaxResponseTokens = 800
    static let invoiceMaxResponseTokens = 900
    static let quickEntryMaxResponseTokens = 900
    static let garageInsightsMaxResponseTokens = 600
    static let paddockNoteMaxResponseTokens = 700
    static let circuitBriefingMaxResponseTokens = 800
    /// Every feature cap, for checks.
    static let featureMaxResponseTokens = [
        setupAdvisorMaxResponseTokens,
        invoiceMaxResponseTokens,
        quickEntryMaxResponseTokens,
        garageInsightsMaxResponseTokens,
        paddockNoteMaxResponseTokens,
        circuitBriefingMaxResponseTokens
    ]

    private static let truncationSuffix = "\n..."

    /// Estimates token count conservatively (~3 characters per token for mixed IT/EN prose and invoice numbers).
    static func estimatedTokenCount(for text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        return Int(ceil(Double(text.count) / 3.0))
    }

    /// Normalizes blank lines/trailing spaces and truncates cleanly at line or word boundaries to fit within `maxTokens`.
    static func truncate(_ rawText: String, maxTokens: Int = maxInputEstimatedTokens) -> String {
        let normalized = normalizeWhitespace(rawText)
        let maxChars = max(0, maxTokens * 3)

        guard maxChars > 0 else {
            return ""
        }
        guard normalized.count > maxChars else {
            return normalized
        }

        guard maxChars > truncationSuffix.count else {
            return String("...".prefix(maxChars))
        }

        let prefixLimit = maxChars - truncationSuffix.count
        let prefixCandidate = String(normalized.prefix(prefixLimit))

        let minimumAcceptableBoundary = prefixLimit / 2
        var cutIndex = prefixCandidate.endIndex

        if let lastNewline = prefixCandidate.lastIndex(of: "\n"),
           prefixCandidate.distance(from: prefixCandidate.startIndex, to: lastNewline) >= minimumAcceptableBoundary {
            cutIndex = lastNewline
        } else if let lastSpace = prefixCandidate.lastIndex(where: { $0 == " " || $0 == "\t" }),
                  prefixCandidate.distance(from: prefixCandidate.startIndex, to: lastSpace) >= minimumAcceptableBoundary {
            cutIndex = lastSpace
        }

        let trimmedPrefix = String(prefixCandidate[..<cutIndex])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedPrefix.isEmpty {
            let fallbackPrefix = prefixCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
            return fallbackPrefix + truncationSuffix
        }

        return trimmedPrefix + truncationSuffix
    }

    /// Builds an explicit bilingual output-language directive for on-device prompts.
    static func languageInstruction(for language: AppLanguage) -> String {
        switch language {
        case .it:
            return "Write all natural-language output fields (title, keyChecks, rationale, notes, symptomDescription, and matchedComponentNames) in natural Italian (it-IT). Keep enum tokens strictly as specified by the schema."
        case .en:
            return "Write all natural-language output fields (title, keyChecks, rationale, notes, symptomDescription, and matchedComponentNames) in natural English (en-US). Keep enum tokens strictly as specified by the schema."
        }
    }

    private static func normalizeWhitespace(_ rawText: String) -> String {
        let unifiedNewlines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = unifiedNewlines
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                var s = String(line)
                while let last = s.last, last == " " || last == "\t" {
                    s.removeLast()
                }
                return s
            }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        return lines.joined(separator: "\n")
    }
}

/// Concrete on-device `FoundationModels` service adapter with availability gating and strict concurrency isolation.
struct LocalAIService: LocalAIServiceProviding {
    static let shared = LocalAIService()

    init() {}

    func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
        AIPromptBudget.languageInstruction(for: language)
    }

    #if canImport(FoundationModels)
    func availability() -> AIAvailabilityStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return .unavailable(.deviceNotEligible)
            case .appleIntelligenceNotEnabled:
                return .unavailable(.appleIntelligenceNotEnabled)
            case .modelNotReady:
                return .unavailable(.modelNotReady)
            @unknown default:
                return .unavailable(.unknown)
            }
        }
    }

    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
        try ensureAvailable()

        let languageRule = currentPromptLanguageInstruction(for: request.language)
        let instructions = """
        You are an expert automotive and motorcycle maintenance engineer advising Overstint users.
        Suggest realistic periodic maintenance intervals, track-wear multipliers (only if track usage is enabled), and up to 3 concise key checks tailored to the specified vehicle.
        Use nil whenever a field does not apply (for example, track multipliers on roadOnly vehicles or rear pads if unknown).
        \(languageRule)
        """

        let promptText = """
        Vehicle Type: \(request.vehicleType.rawValue)
        Track Usage Mode: \(request.trackUsageMode.rawValue)
        Usage Unit: \(request.usageUnit.rawValue)
        Brand: \(request.brand.isEmpty ? "Unknown" : request.brand)
        Model: \(request.model.isEmpty ? "Unknown" : request.model)
        Model Year: \(request.year)
        Current Counter: \(String(format: "%.1f", request.currentCounter)) \(request.usageUnit.rawValue)
        """

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: Prompt(promptText),
                generating: GenerableSetupAdvisorPlan.self,
                options: generationOptions(maxResponseTokens: AIPromptBudget.setupAdvisorMaxResponseTokens)
            )
            let generated = response.content
            return SetupAdvisorPlan(
                serviceIntervalUsage: generated.serviceIntervalUsage,
                serviceIntervalMonths: generated.serviceIntervalMonths,
                brakePadsFrontUsage: generated.brakePadsFrontUsage,
                brakePadsRearUsage: generated.brakePadsRearUsage,
                tiresUsage: generated.tiresUsage,
                tiresMonths: generated.tiresMonths,
                serviceTrackMultiplier: generated.serviceTrackMultiplier,
                brakePadsTrackMultiplier: generated.brakePadsTrackMultiplier,
                tiresTrackMultiplier: generated.tiresTrackMultiplier,
                keyChecks: generated.keyChecks.compactMap { AIParsingHelpers.sanitizedOptionalText($0) },
                rationale: AIParsingHelpers.sanitizedOptionalText(generated.rationale)
            )
        } catch let generationError as LanguageModelSession.GenerationError {
            throw mapGenerationError(generationError)
        } catch let serviceError as AIServiceError {
            throw serviceError
        } catch {
            throw AIServiceError.generationFailed(error.localizedDescription)
        }
    }

    func parseInvoice(
        ocrText: String,
        vehicleContext: AIVehicleContext,
        language: AppLanguage
    ) async throws -> ParsedInvoiceData {
        try ensureAvailable()

        let trimmedInput = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            throw AIServiceError.emptyInput
        }

        let languageRule = currentPromptLanguageInstruction(for: language)
        let instructions = """
        You extract structured vehicle maintenance records from raw Italian or English workshop invoice OCR text.
        Be conservative: return nil for any field not clearly present on the invoice.
        Match serviced items against the vehicle's component names when possible.
        Use YYYY-MM-DD for isoDate.
        \(languageRule)
        """

        let contextHeader = formatVehicleContextHeader(vehicleContext)
        let remainingTokens = max(
            512,
            AIPromptBudget.maxInputEstimatedTokens - AIPromptBudget.estimatedTokenCount(for: contextHeader)
        )
        let truncatedOCR = AIPromptBudget.truncate(trimmedInput, maxTokens: remainingTokens)

        let promptText = """
        \(contextHeader)

        Invoice OCR Text:
        \(truncatedOCR)
        """

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: Prompt(promptText),
                generating: GenerableParsedInvoiceData.self,
                options: generationOptions(maxResponseTokens: AIPromptBudget.invoiceMaxResponseTokens)
            )
            let generated = response.content
            return ParsedInvoiceData(
                category: AIParsingHelpers.parseServiceCategory(generated.category),
                title: AIParsingHelpers.sanitizedOptionalText(generated.title),
                isoDate: AIParsingHelpers.sanitizedOptionalText(generated.isoDate),
                counterAtService: AIParsingHelpers.sanitizedCost(generated.counterAtService),
                performedBy: AIParsingHelpers.parsePerformerType(generated.performedBy),
                workshopName: AIParsingHelpers.sanitizedOptionalText(generated.workshopName),
                partsCost: AIParsingHelpers.sanitizedCost(generated.partsCost),
                laborCost: AIParsingHelpers.sanitizedCost(generated.laborCost),
                totalCost: AIParsingHelpers.sanitizedCost(generated.totalCost),
                matchedComponentNames: generated.matchedComponentNames.compactMap {
                    AIParsingHelpers.sanitizedOptionalText($0)
                },
                symptomDescription: AIParsingHelpers.sanitizedOptionalText(generated.symptomDescription),
                claimNumber: AIParsingHelpers.sanitizedOptionalText(generated.claimNumber),
                notes: AIParsingHelpers.sanitizedOptionalText(generated.notes)
            )
        } catch let generationError as LanguageModelSession.GenerationError {
            throw mapGenerationError(generationError)
        } catch let serviceError as AIServiceError {
            throw serviceError
        } catch {
            throw AIServiceError.generationFailed(error.localizedDescription)
        }
    }

    func parseQuickEntry(
        text: String,
        vehicleContext: AIVehicleContext,
        language: AppLanguage
    ) async throws -> QuickEntryParsedData {
        try ensureAvailable()

        let trimmedInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            throw AIServiceError.emptyInput
        }

        let languageRule = currentPromptLanguageInstruction(for: language)
        let instructions = """
        You convert a user's Italian or English natural-language maintenance note into structured service log fields.
        Be conservative: return nil for any detail not stated in the note.
        Match mentioned services against the vehicle's component names when possible.
        Use YYYY-MM-DD for explicit dates, or 'today'/'yesterday' if relative.
        \(languageRule)
        """

        let contextHeader = formatVehicleContextHeader(vehicleContext)
        let remainingTokens = max(
            512,
            AIPromptBudget.maxInputEstimatedTokens - AIPromptBudget.estimatedTokenCount(for: contextHeader)
        )
        let truncatedNote = AIPromptBudget.truncate(trimmedInput, maxTokens: remainingTokens)

        let promptText = """
        \(contextHeader)

        User Note:
        \(truncatedNote)
        """

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: Prompt(promptText),
                generating: GenerableQuickEntryParsedData.self,
                options: generationOptions(maxResponseTokens: AIPromptBudget.quickEntryMaxResponseTokens)
            )
            let generated = response.content
            return QuickEntryParsedData(
                category: AIParsingHelpers.parseServiceCategory(generated.category),
                title: AIParsingHelpers.sanitizedOptionalText(generated.title),
                isoDate: AIParsingHelpers.sanitizedOptionalText(generated.isoDate),
                counterAtService: AIParsingHelpers.sanitizedCost(generated.counterAtService),
                performedBy: AIParsingHelpers.parsePerformerType(generated.performedBy),
                workshopName: AIParsingHelpers.sanitizedOptionalText(generated.workshopName),
                partsCost: AIParsingHelpers.sanitizedCost(generated.partsCost),
                laborCost: AIParsingHelpers.sanitizedCost(generated.laborCost),
                totalCost: AIParsingHelpers.sanitizedCost(generated.totalCost),
                matchedComponentNames: generated.matchedComponentNames.compactMap {
                    AIParsingHelpers.sanitizedOptionalText($0)
                },
                symptomDescription: AIParsingHelpers.sanitizedOptionalText(generated.symptomDescription),
                downtimeDays: generated.downtimeDays.flatMap { $0 >= 0 ? $0 : nil },
                warrantyType: AIParsingHelpers.parseWarrantyClaimType(generated.warrantyType),
                claimNumber: AIParsingHelpers.sanitizedOptionalText(generated.claimNumber),
                coveredValueEstimate: AIParsingHelpers.sanitizedCost(generated.coveredValueEstimate),
                notes: AIParsingHelpers.sanitizedOptionalText(generated.notes)
            )
        } catch let generationError as LanguageModelSession.GenerationError {
            throw mapGenerationError(generationError)
        } catch let serviceError as AIServiceError {
            throw serviceError
        } catch {
            throw AIServiceError.generationFailed(error.localizedDescription)
        }
    }

    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
        try ensureAvailable()

        let languageRule = currentPromptLanguageInstruction(for: input.language)
        let outputLanguageName = input.language == .it ? "Italian (it-IT)" : "English (en-US)"
        let instructions = """
        You are an automotive and motorcycle garage advisor analyzing ownership spend and wear alerts for Overstint.
        Write 2 to 3 concise, factual, practical insights in \(outputLanguageName).
        Reference only numbers and component names present in the provided metrics; never invent data.
        \(languageRule)
        """

        let scopeLine = input.filteredVehicleName.map { "Filtered Vehicle: \($0)" }
            ?? "Scope: All vehicles (\(input.vehicleCount))"
        let overdueLine = input.overdueComponentNames.isEmpty
            ? "None"
            : input.overdueComponentNames.prefix(8).joined(separator: ", ")
        let upcomingLine = input.upcomingComponentNames.isEmpty
            ? "None"
            : input.upcomingComponentNames.prefix(8).joined(separator: ", ")

        let rawPrompt = """
        Period: \(input.periodLabel)
        \(scopeLine)
        Currency: \(input.currencyCode)
        Total Spend: \(String(format: "%.2f", input.totalSpend))
        Ordinary Maintenance: \(String(format: "%.2f", input.ordinarySpend))
        Unexpected Repairs: \(String(format: "%.2f", input.unexpectedRepairSpend))
        Bureaucracy (Tax/Insurance/Inspection): \(String(format: "%.2f", input.bureaucracySpend))
        Track Season: \(String(format: "%.2f", input.trackSeasonSpend))
        Estimated DIY + Warranty Savings: \(String(format: "%.2f", input.estimatedSavings))
        Cost Per Unit: \(input.costPerUnitFormatted ?? "Unavailable")
        Overdue Components: \(overdueLine)
        Upcoming Components: \(upcomingLine)
        """
        let promptText = AIPromptBudget.truncate(rawPrompt, maxTokens: AIPromptBudget.maxInputEstimatedTokens)

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: Prompt(promptText),
                generating: GenerableGarageInsights.self,
                options: generationOptions(maxResponseTokens: AIPromptBudget.garageInsightsMaxResponseTokens)
            )
            var seen: Set<String> = []
            var sanitized: [String] = []
            for rawInsight in response.content.insights {
                guard let cleaned = AIParsingHelpers.sanitizedOptionalText(rawInsight) else {
                    continue
                }
                let dedupeKey = cleaned.lowercased()
                guard seen.insert(dedupeKey).inserted else {
                    continue
                }
                sanitized.append(cleaned)
                if sanitized.count == 3 {
                    break
                }
            }
            guard !sanitized.isEmpty else {
                throw AIServiceError.decodingFailed
            }
            return sanitized
        } catch let generationError as LanguageModelSession.GenerationError {
            throw mapGenerationError(generationError)
        } catch let serviceError as AIServiceError {
            throw serviceError
        } catch {
            throw AIServiceError.generationFailed(error.localizedDescription)
        }
    }

    func parsePaddockSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionNoteParsedData {
        try ensureAvailable()

        let trimmedInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            throw AIServiceError.emptyInput
        }

        let languageRule = currentPromptLanguageInstruction(for: language)
        let instructions = """
        You convert an Italian or English track-day paddock voice/text note into structured session telemetry and rider feedback.
        Be conservative: return nil for any field not clearly stated in the note.
        The user's default pressure unit is \(pressureUnit.rawValue). Set pressureUnitToken to 'bar' or 'psi' only if explicitly stated in the note, else nil.
        Extract hot pressures (on warmers / grid) separately from return pressures (off-track / pit-in).
        Preserve bestLapText as written (for example '1:58.42') and also convert it to total seconds in bestLapSeconds when clear.
        \(languageRule)
        """

        let contextHeader = "Default Pressure Unit: \(pressureUnit.rawValue)"
        let remainingTokens = max(
            512,
            AIPromptBudget.maxInputEstimatedTokens - AIPromptBudget.estimatedTokenCount(for: contextHeader)
        )
        let truncatedNote = AIPromptBudget.truncate(trimmedInput, maxTokens: remainingTokens)

        let promptText = """
        \(contextHeader)

        Paddock Session Note:
        \(truncatedNote)
        """

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: Prompt(promptText),
                generating: GenerablePaddockSessionNote.self,
                options: generationOptions(maxResponseTokens: AIPromptBudget.paddockNoteMaxResponseTokens)
            )
            let generated = response.content
            return PaddockSessionNoteParsedData(
                frontPressureHot: sanitizedPositiveFinite(generated.frontPressureHot),
                rearPressureHot: sanitizedPositiveFinite(generated.rearPressureHot),
                frontPressureReturn: sanitizedPositiveFinite(generated.frontPressureReturn),
                rearPressureReturn: sanitizedPositiveFinite(generated.rearPressureReturn),
                pressureUnitToken: AIParsingHelpers.sanitizedOptionalText(generated.pressureUnitToken),
                bestLapText: AIParsingHelpers.sanitizedOptionalText(generated.bestLapText),
                bestLapSeconds: sanitizedPositiveFinite(generated.bestLapSeconds),
                riderFeedback: AIParsingHelpers.sanitizedOptionalText(generated.riderFeedback),
                setupDeltaNotes: AIParsingHelpers.sanitizedOptionalText(generated.setupDeltaNotes)
            )
        } catch let generationError as LanguageModelSession.GenerationError {
            throw mapGenerationError(generationError)
        } catch let serviceError as AIServiceError {
            throw serviceError
        } catch {
            throw AIServiceError.generationFailed(error.localizedDescription)
        }
    }

    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
        try ensureAvailable()

        let languageRule = currentPromptLanguageInstruction(for: input.language)
        let outputLanguageName = input.language == .it ? "Italian (it-IT)" : "English (en-US)"
        let temperatureUnitLabel = input.temperatureUnit == .celsius ? "°C" : "°F"
        let instructions = """
        You are an expert track-day race engineer advising an Overstint rider or driver before a track session.
        Write a concise 1-2 sentence summary and 2 to 4 practical, actionable paddock reminder bullet points in \(outputLanguageName).
        Reference only data provided in the telemetry snapshot (pressures in \(input.pressureUnit.rawValue), temperatures in \(temperatureUnitLabel), lap times, setup targets, tire heat cycles, and checklist items); never invent numbers.
        \(languageRule)
        """

        let promptLocale = L10n.locale(for: input.language)
        let circuitDisplay = AIParsingHelpers.sanitizedOptionalText(input.circuitName) ?? "Unspecified Circuit"
        let ambientDisplay = input.ambientTempC.map {
            OverstintFormatters.temperature(
                fromCelsius: $0,
                temperatureUnit: input.temperatureUnit,
                locale: promptLocale
            )
        } ?? "Unknown"
        let trackDisplay = input.trackTempC.map {
            OverstintFormatters.temperature(
                fromCelsius: $0,
                temperatureUnit: input.temperatureUnit,
                locale: promptLocale
            )
        } ?? "Unknown"
        let bestLapDisplay = input.bestCircuitLapSeconds.map {
            TrackEngine.formatLapTime($0)
        } ?? "None"
        let hotPressuresDisplay = formattedPromptPressurePair(
            frontBar: input.lastHotFrontBar,
            rearBar: input.lastHotRearBar,
            unit: input.pressureUnit,
            locale: promptLocale
        )
        let returnPressuresDisplay = formattedPromptPressurePair(
            frontBar: input.lastReturnFrontBar,
            rearBar: input.lastReturnRearBar,
            unit: input.pressureUnit,
            locale: promptLocale
        )

        let rawPrompt = """
        Vehicle: \(input.vehicleName) (\(input.vehicleType.rawValue), \(input.usageUnit.rawValue))
        Circuit: \(circuitDisplay)
        Weather: \(input.weatherCondition.rawValue) | Ambient: \(ambientDisplay) | Track: \(trackDisplay)
        Pressure Unit: \(input.pressureUnit.rawValue) | Temperature Unit: \(temperatureUnitLabel)
        Active Setup: \(AIParsingHelpers.sanitizedOptionalText(input.activeSetupName) ?? "None")
        Active Setup Targets: \(AIParsingHelpers.sanitizedOptionalText(input.activeSetupTargetsSummary) ?? "None")
        Previous Circuit Sessions: \(input.previousCircuitSessionsCount)
        Best Previous Circuit Lap: \(bestLapDisplay)
        Last Hot Pressures: \(hotPressuresDisplay)
        Last Return Pressures: \(returnPressuresDisplay)
        Last Session Notes: \(AIParsingHelpers.sanitizedOptionalText(input.lastFeedbackNotes) ?? "None")
        Tire Heat Cycles: \(AIParsingHelpers.sanitizedOptionalText(input.tireHeatCyclesSummary) ?? "None")
        Unchecked Pre-Track Checklist Items: \(input.uncheckedPreTrackCount)
        """
        let promptText = AIPromptBudget.truncate(rawPrompt, maxTokens: AIPromptBudget.maxInputEstimatedTokens)

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: Prompt(promptText),
                generating: GenerableCircuitBriefing.self,
                options: generationOptions(maxResponseTokens: AIPromptBudget.circuitBriefingMaxResponseTokens)
            )
            let summary = AIParsingHelpers.sanitizedOptionalText(response.content.summary)
            var seen: Set<String> = []
            var bullets: [String] = []
            for rawBullet in response.content.bulletPoints {
                guard let cleaned = AIParsingHelpers.sanitizedOptionalText(rawBullet) else {
                    continue
                }
                let dedupeKey = cleaned.lowercased()
                guard seen.insert(dedupeKey).inserted else {
                    continue
                }
                bullets.append(cleaned)
                if bullets.count == 4 {
                    break
                }
            }
            guard summary != nil || !bullets.isEmpty else {
                throw AIServiceError.decodingFailed
            }
            return CircuitBriefingGeneratedPayload(
                summary: summary ?? "",
                bulletPoints: bullets
            )
        } catch let generationError as LanguageModelSession.GenerationError {
            throw mapGenerationError(generationError)
        } catch let serviceError as AIServiceError {
            throw serviceError
        } catch {
            throw AIServiceError.generationFailed(error.localizedDescription)
        }
    }

    private func sanitizedPositiveFinite(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    private func formattedPromptPressurePair(
        frontBar: Double?,
        rearBar: Double?,
        unit: TrackEngine.PressureUnitPreference,
        locale: Locale
    ) -> String {
        let frontText = frontBar.map {
            "F " + OverstintFormatters.pressure(fromBar: $0, pressureUnit: unit, locale: locale)
        }
        let rearText = rearBar.map {
            "R " + OverstintFormatters.pressure(fromBar: $0, pressureUnit: unit, locale: locale)
        }
        switch (frontText, rearText) {
        case let (f?, r?):
            return "\(f) / \(r)"
        case let (f?, nil):
            return f
        case let (nil, r?):
            return r
        case (nil, nil):
            return "None"
        }
    }

    private func ensureAvailable() throws {
        let status = availability()
        guard case .available = status else {
            throw AIServiceError.unavailable(status.unavailabilityReason ?? .unknown)
        }
    }

    private func formatVehicleContextHeader(_ vehicleContext: AIVehicleContext) -> String {
        let componentLines = vehicleContext.components
            .prefix(30)
            .map { component in
                "- \(component.name) [category: \(component.category.rawValue), active: \(component.isActive)]"
            }
            .joined(separator: "\n")

        return """
        Vehicle: \(vehicleContext.name) (\(vehicleContext.brand) \(vehicleContext.model) \(vehicleContext.year))
        Type: \(vehicleContext.vehicleType.rawValue), Mode: \(vehicleContext.trackUsageMode.rawValue), Unit: \(vehicleContext.usageUnit.rawValue)
        Current Counter: \(String(format: "%.1f", vehicleContext.currentCounter))
        Tracked Components:
        \(componentLines.isEmpty ? "- None" : componentLines)
        """
    }

    private func mapGenerationError(_ error: LanguageModelSession.GenerationError) -> AIServiceError {
        switch error {
        case .exceededContextWindowSize:
            return .contextWindowExceeded
        case .guardrailViolation:
            return .guardrailViolation
        case .refusal:
            return .refused
        case .unsupportedLanguageOrLocale:
            return .unsupportedLocale
        case .decodingFailure:
            return .decodingFailed
        case .assetsUnavailable:
            return .unavailable(.modelNotReady)
        case .unsupportedGuide, .rateLimited, .concurrentRequests:
            return .generationFailed(error.localizedDescription)
        @unknown default:
            return .generationFailed(error.localizedDescription)
        }
    }

    @Generable
    struct GenerableSetupAdvisorPlan {
        @Guide(description: "Recommended scheduled service interval in the vehicle's usage unit, or nil if unknown")
        var serviceIntervalUsage: Double?

        @Guide(description: "Recommended scheduled service interval in calendar months, or nil if unknown")
        var serviceIntervalMonths: Int?

        @Guide(description: "Recommended front brake pads interval in usage units, or nil if unknown")
        var brakePadsFrontUsage: Double?

        @Guide(description: "Recommended rear brake pads interval in usage units, or nil if unknown")
        var brakePadsRearUsage: Double?

        @Guide(description: "Recommended tire replacement interval in usage units, or nil if unknown")
        var tiresUsage: Double?

        @Guide(description: "Recommended tire age limit in calendar months, or nil if unknown")
        var tiresMonths: Int?

        @Guide(description: "Track wear multiplier for scheduled service (e.g. 2.0), or nil for road-only vehicles")
        var serviceTrackMultiplier: Double?

        @Guide(description: "Track wear multiplier for brake pads (e.g. 3.0), or nil for road-only vehicles")
        var brakePadsTrackMultiplier: Double?

        @Guide(description: "Track wear multiplier for tires (e.g. 2.5), or nil for road-only vehicles")
        var tiresTrackMultiplier: Double?

        @Guide(description: "Up to 3 concise model-specific key inspection checks in the requested output language", .maximumCount(3))
        var keyChecks: [String]

        @Guide(description: "Brief 1-2 sentence explanation in the requested output language, or nil")
        var rationale: String?
    }

    @Generable
    struct GenerableParsedInvoiceData {
        @Guide(description: "Service log category token", .anyOf(["ordinary", "unexpectedRepair", "warranty"]))
        var category: String

        @Guide(description: "Concise service title in the requested output language, or nil")
        var title: String?

        @Guide(description: "Invoice date in strict YYYY-MM-DD format, or nil if absent")
        var isoDate: String?

        @Guide(description: "Odometer or engine-hour reading recorded on the invoice, or nil")
        var counterAtService: Double?

        @Guide(description: "Performer token: diy, workshop, or authorizedDealer, or nil if unclear")
        var performedBy: String?

        @Guide(description: "Workshop or dealership name, or nil if absent")
        var workshopName: String?

        @Guide(description: "Parts cost if itemized, or nil")
        var partsCost: Double?

        @Guide(description: "Labor cost if itemized, or nil")
        var laborCost: Double?

        @Guide(description: "Grand total paid on the invoice, or nil")
        var totalCost: Double?

        @Guide(description: "Up to 12 names of serviced components or maintenance items listed on the invoice", .maximumCount(12))
        var matchedComponentNames: [String]

        @Guide(description: "Symptom or failure description for repairs or warranty claims, or nil")
        var symptomDescription: String?

        @Guide(description: "Warranty or recall claim reference number, or nil")
        var claimNumber: String?

        @Guide(description: "Concise additional notes in the requested output language, or nil")
        var notes: String?
    }

    @Generable
    struct GenerableQuickEntryParsedData {
        @Guide(description: "Service log category token", .anyOf(["ordinary", "unexpectedRepair", "warranty"]))
        var category: String

        @Guide(description: "Concise service title in the requested output language, or nil")
        var title: String?

        @Guide(description: "Date in strict YYYY-MM-DD format, or 'today'/'yesterday' if relative, or nil")
        var isoDate: String?

        @Guide(description: "Odometer or engine-hour reading mentioned in the note, or nil")
        var counterAtService: Double?

        @Guide(description: "Performer token: diy, workshop, or authorizedDealer, or nil if unclear")
        var performedBy: String?

        @Guide(description: "Workshop or dealership name if mentioned, or nil")
        var workshopName: String?

        @Guide(description: "Parts cost if mentioned, or nil")
        var partsCost: Double?

        @Guide(description: "Labor cost if mentioned, or nil")
        var laborCost: Double?

        @Guide(description: "Total cost paid if mentioned, or nil")
        var totalCost: Double?

        @Guide(description: "Up to 12 names of serviced components mentioned in the note", .maximumCount(12))
        var matchedComponentNames: [String]

        @Guide(description: "Symptom or failure description if mentioned, or nil")
        var symptomDescription: String?

        @Guide(description: "Vehicle downtime in whole days if mentioned, or nil")
        var downtimeDays: Int?

        @Guide(description: "Warranty type token: legalManufacturer, extended, or officialRecall, or nil")
        var warrantyType: String?

        @Guide(description: "Warranty or recall claim number if mentioned, or nil")
        var claimNumber: String?

        @Guide(description: "Estimated repair value covered under warranty if mentioned, or nil")
        var coveredValueEstimate: Double?

        @Guide(description: "Concise remaining notes in the requested output language, or nil")
        var notes: String?
    }

    @Generable
    struct GenerableGarageInsights {
        @Guide(description: "2 to 3 concise, practical vehicle ownership and maintenance insights in the requested output language", .maximumCount(3))
        var insights: [String]
    }

    @Generable
    struct GenerablePaddockSessionNote {
        @Guide(description: "Front tire hot pressure (on warmers / grid) mentioned in the note as a number without unit, or nil if absent")
        var frontPressureHot: Double?

        @Guide(description: "Rear tire hot pressure (on warmers / grid) mentioned in the note as a number without unit, or nil if absent")
        var rearPressureHot: Double?

        @Guide(description: "Front tire return pressure immediately off-track mentioned in the note as a number without unit, or nil if absent")
        var frontPressureReturn: Double?

        @Guide(description: "Rear tire return pressure immediately off-track mentioned in the note as a number without unit, or nil if absent")
        var rearPressureReturn: Double?

        @Guide(description: "Explicit pressure unit stated in the note ('bar' or 'psi'), or nil if omitted")
        var pressureUnitToken: String?

        @Guide(description: "Best lap time string as written (for example '1:58.42'), or nil if absent")
        var bestLapText: String?

        @Guide(description: "Best lap time converted to total seconds (for example 118.42 for 1:58.42), or nil if absent")
        var bestLapSeconds: Double?

        @Guide(description: "Concise rider handling, grip, or braking feedback in the requested output language, or nil")
        var riderFeedback: String?

        @Guide(description: "Concise setup adjustments or click changes mentioned in the note in the requested output language, or nil")
        var setupDeltaNotes: String?
    }

    @Generable
    struct GenerableCircuitBriefing {
        @Guide(description: "Concise 1-2 sentence pre-circuit briefing summary in the requested output language")
        var summary: String

        @Guide(description: "2 to 4 concise, practical paddock reminder bullet points in the requested output language", .maximumCount(4))
        var bulletPoints: [String]
    }

    /// Caps a structured answer, so a runaway generation cannot go on.
    private func generationOptions(maxResponseTokens: Int) -> GenerationOptions {
        var options = GenerationOptions()
        options.maximumResponseTokens = maxResponseTokens
        return options
    }

    /// Caps the structured answer of a document read.
    private func documentGenerationOptions() -> GenerationOptions {
        generationOptions(maxResponseTokens: AIPromptBudget.documentMaxResponseTokens)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        try ensureAvailable()

        let session = LanguageModelSession(instructions: """
        Extract vehicle registration (Italian Carta di Circolazione / Documento Unico / EU registration certificate) fields from OCR text.
        Follow standard EU/Italian harmonized field codes carefully:
        - (A) = License plate (Targa). Italian format is 5-7 alphanumeric chars (e.g. AB123CD for cars, CD09876 for motorcycles). NEVER put a 17-character VIN in licensePlate.
        - (B) = First registration date (Data di prima immatricolazione). It is the ONLY date to return as registrationDateISO. Convert DD.MM.YYYY or DD/MM/YYYY to YYYY-MM-DD.
        - NEVER return as registrationDateISO: the owner's date of birth, the (I) date (registration to the current owner), issue dates, or approval numbers such as (V.9) "134/2014/UE". If (B) is not clearly present, leave registrationDateISO nil.
        - (D.1) = Manufacturer brand (Marca), e.g. KTM, DUCATI, BMW, YAMAHA, APRILIA.
        - (D.3) = Commercial model name (Denominazione commerciale). Prefer (D.3) over internal type code (D.2). Do NOT repeat the brand in model: if (D.1) is "BRAND" and (D.3) is "BRAND MODEL X", return "MODEL X".
        - (E) = Vehicle Identification Number / VIN / Numero di telaio. MUST be the 17-character alphanumeric chassis code (e.g. VBK..., ZDM..., WBA..., JYARN..., excluding I, O, Q). NEVER put the license plate (A), approval code (K), or document number into vin.
        Return only values clearly present in the text; leave missing fields nil.
        \(currentPromptLanguageInstruction(for: language))
        """)
        let clipped = String(ocrText.prefix(4000))
        let response = try await session.respond(
            to: clipped,
            generating: GeneratedRegistration.self,
            options: documentGenerationOptions()
        )
        let generated = response.content
        let parsedDate = AIParsingHelpers.parseDate(generated.registrationDateISO)

        var cleanedPlate = generated.licensePlate?
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
            .uppercased()
        var cleanedVin = generated.vin?
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
            .uppercased()

        // Sanity guard: never confuse a 17-char VIN with a short license plate
        if let p = cleanedPlate, p.count >= 15 {
            if cleanedVin == nil || (cleanedVin?.count ?? 0) < 15 {
                cleanedVin = p
            }
            cleanedPlate = nil
        }
        if let v = cleanedVin, v.count < 11 {
            if cleanedPlate == nil {
                cleanedPlate = v
            }
            cleanedVin = nil
        }

        let resolvedYear: Int? = parsedDate.map { Calendar.current.component(.year, from: $0) }

        return ParsedRegistrationDocument(
            brand: generated.brand?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines),
            model: generated.model?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines),
            year: resolvedYear,
            licensePlate: cleanedPlate,
            vin: cleanedVin,
            registrationDate: parsedDate
        )
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        try ensureAvailable()

        let session = LanguageModelSession(instructions: DeadlineDocumentMerge.aiInstructions(for: kind))
        let clipped = String(ocrText.prefix(4000))
        let response = try await session.respond(
            to: clipped,
            generating: GeneratedDeadline.self,
            options: documentGenerationOptions()
        )
        let generated = response.content

        return ParsedDeadlineDocument(
            expiryDate: AIParsingHelpers.parseDate(generated.expiryDateISO),
            cost: generated.cost.flatMap { $0.isFinite && $0 != 0 ? abs($0) : nil },
            providerName: AIParsingHelpers.sanitizedOptionalText(generated.providerName),
            policyOrContractNumber: AIParsingHelpers.sanitizedOptionalText(generated.policyOrContractNumber),
            paymentDate: AIParsingHelpers.parseDate(generated.paymentDateISO),
            intermediaryName: AIParsingHelpers.sanitizedOptionalText(generated.intermediaryName)
        )
    }

    @Generable
    struct GeneratedRegistration {
        @Guide(description: "Vehicle manufacturer brand, e.g. KTM, Ducati, BMW")
        var brand: String?
        @Guide(description: "Vehicle model name")
        var model: String?
        @Guide(description: "License plate number")
        var licensePlate: String?
        @Guide(description: "17-character VIN / chassis number")
        var vin: String?
        @Guide(description: "First registration date from field (B) only, in YYYY-MM-DD format")
        var registrationDateISO: String?
    }

    @Generable
    struct GeneratedDeadline {
        @Guide(description: "Insurance: contract expiry date in YYYY-MM-DD. Road tax receipt: nil")
        var expiryDateISO: String?
        @Guide(description: "Total amount actually paid, fees included, as a positive decimal number")
        var cost: Double?
        @Guide(description: "Insurance company (never the agency or broker). Road tax receipt: nil")
        var providerName: String?
        @Guide(description: "Insurance policy number (never the IUR or producer code). Road tax receipt: nil")
        var policyOrContractNumber: String?
        @Guide(description: "Date the premium or tax was paid, in YYYY-MM-DD")
        var paymentDateISO: String?
        @Guide(description: "Insurance agency, broker or intermediary name, if printed")
        var intermediaryName: String?
    }
    #else
    func availability() -> AIAvailabilityStatus {
        .unavailable(.frameworkUnavailable)
    }

    func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func parseInvoice(
        ocrText: String,
        vehicleContext: AIVehicleContext,
        language: AppLanguage
    ) async throws -> ParsedInvoiceData {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func parseQuickEntry(
        text: String,
        vehicleContext: AIVehicleContext,
        language: AppLanguage
    ) async throws -> QuickEntryParsedData {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func parsePaddockSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionNoteParsedData {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func parseRegistrationDocument(ocrText: String, language: AppLanguage) async throws -> ParsedRegistrationDocument {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }

    func parseInsuranceOrTaxDocument(
        ocrText: String,
        kind: DeadlineKind,
        language: AppLanguage
    ) async throws -> ParsedDeadlineDocument {
        throw AIServiceError.unavailable(.frameworkUnavailable)
    }
    #endif
}
