import Foundation
import SwiftData

/// Normalized, unit-canonical prefill payload mapped from a voice or text paddock session note.
struct PaddockSessionAIPrefill: Sendable, Hashable {
    let frontPressureHotBar: Double?
    let rearPressureHotBar: Double?
    let frontPressureReturnBar: Double?
    let rearPressureReturnBar: Double?
    let manualBestLapSeconds: Double?
    let riderFeedback: String?
    let setupDeltaNotes: String?

    init(
        frontPressureHotBar: Double? = nil,
        rearPressureHotBar: Double? = nil,
        frontPressureReturnBar: Double? = nil,
        rearPressureReturnBar: Double? = nil,
        manualBestLapSeconds: Double? = nil,
        riderFeedback: String? = nil,
        setupDeltaNotes: String? = nil
    ) {
        self.frontPressureHotBar = frontPressureHotBar
        self.rearPressureHotBar = rearPressureHotBar
        self.frontPressureReturnBar = frontPressureReturnBar
        self.rearPressureReturnBar = rearPressureReturnBar
        self.manualBestLapSeconds = manualBestLapSeconds
        self.riderFeedback = riderFeedback
        self.setupDeltaNotes = setupDeltaNotes
    }
}

/// On-device bilingual orchestrator for paddock session note parsing and pre-circuit briefings (`REQ-17`, `REQ-23`).
struct PaddockAssistantAI: Sendable {
    private static let validPressureBarRange: ClosedRange<Double> = 0.5...5.0
    private static let validLapSecondsRange: ClosedRange<Double> = 1.0...3_600.0

    private let aiService: any LocalAIServiceProviding
    private let aiTimeout: Duration
    private let noteGate: OnDeviceAIGate
    private let briefingGate: OnDeviceAIGate

    /// `aiTimeout` and the gates are injectable for tests; the app uses 20 s and one gate per feature.
    init(
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        aiTimeout: Duration = OnDeviceAIRequest.defaultTimeout,
        noteGate: OnDeviceAIGate = .paddockNote,
        briefingGate: OnDeviceAIGate = .circuitBriefing
    ) {
        self.aiService = aiService
        self.aiTimeout = aiTimeout
        self.noteGate = noteGate
        self.briefingGate = briefingGate
    }

    /// Returns current on-device Apple Intelligence availability status.
    func availability() -> AIAvailabilityStatus {
        aiService.availability()
    }

    /// Validates paddock note text, enforces on-device AI availability, parses telemetry/feedback,
    /// and converts pressures into canonical `bar` values with deterministic clamping.
    func parseSessionNote(
        text: String,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage
    ) async throws -> PaddockSessionAIPrefill {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIServiceError.emptyInput
        }

        if case .unavailable(let reason) = aiService.availability() {
            throw AIServiceError.unavailable(reason)
        }

        let service = aiService
        let parsed = try await OnDeviceAIRequest.perform(timeout: aiTimeout, gate: noteGate) {
            try await service.parsePaddockSessionNote(
                text: trimmed,
                pressureUnit: pressureUnit,
                language: language
            )
        }

        return Self.makeSessionPrefill(
            from: parsed,
            defaultPressureUnit: pressureUnit,
            originalText: trimmed
        )
    }

    /// Deterministically normalizes `PaddockSessionNoteParsedData` into canonical `bar` pressures,
    /// parsed lap-time seconds, and sanitized rider/setup notes.
    static func makeSessionPrefill(
        from parsed: PaddockSessionNoteParsedData,
        defaultPressureUnit: TrackEngine.PressureUnitPreference,
        originalText: String
    ) -> PaddockSessionAIPrefill {
        let effectiveUnit = resolvedPressureUnit(
            token: parsed.pressureUnitToken,
            fallback: defaultPressureUnit
        )

        let frontHotBar = normalizedPressureBar(parsed.frontPressureHot, unit: effectiveUnit)
        let rearHotBar = normalizedPressureBar(parsed.rearPressureHot, unit: effectiveUnit)
        let frontReturnBar = normalizedPressureBar(parsed.frontPressureReturn, unit: effectiveUnit)
        let rearReturnBar = normalizedPressureBar(parsed.rearPressureReturn, unit: effectiveUnit)

        let manualBestLapSeconds = resolvedBestLapSeconds(
            lapText: parsed.bestLapText,
            lapSeconds: parsed.bestLapSeconds
        )

        var riderFeedback = AIParsingHelpers.sanitizedOptionalText(parsed.riderFeedback)
        let setupDeltaNotes = AIParsingHelpers.sanitizedOptionalText(parsed.setupDeltaNotes)

        if frontHotBar == nil,
           rearHotBar == nil,
           frontReturnBar == nil,
           rearReturnBar == nil,
           manualBestLapSeconds == nil,
           riderFeedback == nil,
           setupDeltaNotes == nil {
            riderFeedback = AIParsingHelpers.sanitizedOptionalText(originalText)
        }

        return PaddockSessionAIPrefill(
            frontPressureHotBar: frontHotBar,
            rearPressureHotBar: rearHotBar,
            frontPressureReturnBar: frontReturnBar,
            rearPressureReturnBar: rearReturnBar,
            manualBestLapSeconds: manualBestLapSeconds,
            riderFeedback: riderFeedback,
            setupDeltaNotes: setupDeltaNotes
        )
    }

    /// Generates an on-device pre-circuit briefing or degrades seamlessly to a deterministic,
    /// localized offline briefing built from prior circuit sessions, active setup targets, and tire heat cycles.
    func generateCircuitBriefing(
        input: CircuitBriefingInput,
        locale: Locale = .current,
        referenceDate: Date = .now,
        bundle: Bundle = .main
    ) async -> CircuitBriefingResult {
        let fallback = Self.fallbackCircuitBriefing(
            for: input,
            locale: locale,
            bundle: bundle
        )

        guard case .available = aiService.availability() else {
            return CircuitBriefingResult(
                summary: fallback.summary,
                bulletPoints: fallback.bulletPoints,
                isAIGenerated: false,
                generatedAt: referenceDate
            )
        }

        do {
            let service = aiService
            let generated = try await OnDeviceAIRequest.perform(timeout: aiTimeout, gate: briefingGate) {
                try await service.generateCircuitBriefing(input)
            }
            let sanitizedSummary = AIParsingHelpers.sanitizedOptionalText(generated.summary)
            var sanitizedBullets = Self.sanitizeBullets(generated.bulletPoints, limit: 4)

            guard sanitizedSummary != nil || !sanitizedBullets.isEmpty else {
                return CircuitBriefingResult(
                    summary: fallback.summary,
                    bulletPoints: fallback.bulletPoints,
                    isAIGenerated: false,
                    generatedAt: referenceDate
                )
            }

            if sanitizedBullets.count < 2 {
                for extra in fallback.bulletPoints
                where !sanitizedBullets.contains(where: { $0.caseInsensitiveCompare(extra) == .orderedSame }) {
                    sanitizedBullets.append(extra)
                    if sanitizedBullets.count >= 2 {
                        break
                    }
                }
            }

            return CircuitBriefingResult(
                summary: sanitizedSummary ?? fallback.summary,
                bulletPoints: sanitizedBullets,
                isAIGenerated: true,
                generatedAt: referenceDate
            )
        } catch {
            return CircuitBriefingResult(
                summary: fallback.summary,
                bulletPoints: fallback.bulletPoints,
                isAIGenerated: false,
                generatedAt: referenceDate
            )
        }
    }

    /// Builds a deterministic bilingual pre-circuit briefing from circuit history, setup targets,
    /// tire heat cycles, weather conditions, and unchecked `Track Ready` checklist items.
    static func fallbackCircuitBriefing(
        for input: CircuitBriefingInput,
        locale: Locale = .current,
        bundle: Bundle = .main
    ) -> CircuitBriefingGeneratedPayload {
        let circuitDisplay = AIParsingHelpers.sanitizedOptionalText(input.circuitName)
            ?? L10n.string("track.briefing.fallback.circuit_default", language: input.language, bundle: bundle)
        let setupDisplay = AIParsingHelpers.sanitizedOptionalText(input.activeSetupName)

        let summary: String
        if input.previousCircuitSessionsCount > 0 {
            if let setupDisplay {
                summary = L10n.format(
                    "track.briefing.fallback.summary_with_history_and_setup",
                    language: input.language,
                    bundle: bundle,
                    circuitDisplay,
                    Int64(input.previousCircuitSessionsCount),
                    setupDisplay
                )
            } else {
                summary = L10n.format(
                    "track.briefing.fallback.summary_with_history",
                    language: input.language,
                    bundle: bundle,
                    circuitDisplay,
                    Int64(input.previousCircuitSessionsCount)
                )
            }
        } else if let setupDisplay {
            summary = L10n.format(
                "track.briefing.fallback.summary_first_visit_with_setup",
                language: input.language,
                bundle: bundle,
                circuitDisplay,
                setupDisplay
            )
        } else {
            summary = L10n.format(
                "track.briefing.fallback.summary_first_visit",
                language: input.language,
                bundle: bundle,
                circuitDisplay
            )
        }

        var bullets: [String] = []

        // Bullet 1: Best circuit lap + recent hot/return pressures, or first-visit baseline reminder.
        let bestLapFormatted: String?
        if let bestLap = input.bestCircuitLapSeconds, bestLap.isFinite, bestLap > 0 {
            bestLapFormatted = TrackEngine.formatLapTime(bestLap)
        } else {
            bestLapFormatted = nil
        }

        let hotPair = formattedPressurePair(
            frontBar: input.lastHotFrontBar,
            rearBar: input.lastHotRearBar,
            unit: input.pressureUnit,
            language: input.language,
            locale: locale,
            bundle: bundle
        )
        let returnPair = formattedPressurePair(
            frontBar: input.lastReturnFrontBar,
            rearBar: input.lastReturnRearBar,
            unit: input.pressureUnit,
            language: input.language,
            locale: locale,
            bundle: bundle
        )

        let pressureSummary: String?
        switch (hotPair, returnPair) {
        case let (hot?, ret?):
            pressureSummary = L10n.format(
                "track.briefing.fallback.pressures_hot_return",
                language: input.language,
                bundle: bundle,
                hot,
                ret
            )
        case let (hot?, nil):
            pressureSummary = L10n.format(
                "track.briefing.fallback.pressures_hot_only",
                language: input.language,
                bundle: bundle,
                hot
            )
        case let (nil, ret?):
            pressureSummary = L10n.format(
                "track.briefing.fallback.pressures_return_only",
                language: input.language,
                bundle: bundle,
                ret
            )
        case (nil, nil):
            pressureSummary = nil
        }

        switch (bestLapFormatted, pressureSummary) {
        case let (lap?, pressures?):
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_telemetry_lap_pressures",
                    language: input.language,
                    bundle: bundle,
                    lap,
                    pressures
                )
            )
        case let (lap?, nil):
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_telemetry_lap_only",
                    language: input.language,
                    bundle: bundle,
                    lap
                )
            )
        case let (nil, pressures?):
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_telemetry_pressures_only",
                    language: input.language,
                    bundle: bundle,
                    pressures
                )
            )
        case (nil, nil):
            bullets.append(
                L10n.string(
                    "track.briefing.fallback.bullet_baseline_reminder",
                    language: input.language,
                    bundle: bundle
                )
            )
        }

        // Bullet 2: Active setup target pressures and/or setup name.
        let targetsDisplay = AIParsingHelpers.sanitizedOptionalText(input.activeSetupTargetsSummary)
        switch (setupDisplay, targetsDisplay) {
        case let (setup?, targets?):
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_setup_with_targets",
                    language: input.language,
                    bundle: bundle,
                    setup,
                    targets
                )
            )
        case let (setup?, nil):
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_setup_only",
                    language: input.language,
                    bundle: bundle,
                    setup
                )
            )
        case let (nil, targets?):
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_targets_only",
                    language: input.language,
                    bundle: bundle,
                    targets
                )
            )
        case (nil, nil):
            break
        }

        // Bullet 3: Active tire heat-cycle status.
        if let heatSummary = AIParsingHelpers.sanitizedOptionalText(input.tireHeatCyclesSummary) {
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_heat_cycles",
                    language: input.language,
                    bundle: bundle,
                    heatSummary
                )
            )
        }

        // Bullet 4: Unchecked Track Ready checklist reminder.
        if input.uncheckedPreTrackCount > 0 {
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_checklist_pending",
                    language: input.language,
                    bundle: bundle,
                    Int64(input.uncheckedPreTrackCount)
                )
            )
        }

        // Optional extra context if room remains (< 4 bullets): prior rider feedback or weather/temp conditions.
        if bullets.count < 4, let lastFeedback = AIParsingHelpers.sanitizedOptionalText(input.lastFeedbackNotes) {
            bullets.append(
                L10n.format(
                    "track.briefing.fallback.bullet_last_feedback",
                    language: input.language,
                    bundle: bundle,
                    lastFeedback
                )
            )
        }

        if bullets.count < 2 {
            let weatherText = L10n.string(
                input.weatherCondition.localizationKey,
                language: input.language,
                bundle: bundle
            )
            let ambientText = input.ambientTempC.map {
                OverstintFormatters.temperature(
                    fromCelsius: $0,
                    temperatureUnit: input.temperatureUnit,
                    locale: locale,
                    bundle: bundle
                )
            }
            let trackText = input.trackTempC.map {
                OverstintFormatters.temperature(
                    fromCelsius: $0,
                    temperatureUnit: input.temperatureUnit,
                    locale: locale,
                    bundle: bundle
                )
            }

            switch (ambientText, trackText) {
            case let (ambient?, track?):
                bullets.append(
                    L10n.format(
                        "track.briefing.fallback.bullet_conditions_full",
                        language: input.language,
                        bundle: bundle,
                        weatherText,
                        ambient,
                        track
                    )
                )
            case let (ambient?, nil):
                bullets.append(
                    L10n.format(
                        "track.briefing.fallback.bullet_conditions_ambient",
                        language: input.language,
                        bundle: bundle,
                        weatherText,
                        ambient
                    )
                )
            case let (nil, track?):
                bullets.append(
                    L10n.format(
                        "track.briefing.fallback.bullet_conditions_track",
                        language: input.language,
                        bundle: bundle,
                        weatherText,
                        track
                    )
                )
            case (nil, nil):
                bullets.append(
                    L10n.format(
                        "track.briefing.fallback.bullet_conditions_weather",
                        language: input.language,
                        bundle: bundle,
                        weatherText
                    )
                )
            }
        }

        return CircuitBriefingGeneratedPayload(
            summary: summary,
            bulletPoints: sanitizeBullets(bullets, limit: 4)
        )
    }

    /// Extracts a pure `Sendable` `CircuitBriefingInput` snapshot from a SwiftData `Vehicle` on `@MainActor`.
    @MainActor
    static func makeCircuitBriefingInput(
        for vehicle: Vehicle,
        circuitName: String,
        weatherCondition: TrackWeather = .sunny,
        ambientTempC: Double? = nil,
        trackTempC: Double? = nil,
        activeSetup: VehicleSetup? = nil,
        pressureUnit: TrackEngine.PressureUnitPreference,
        temperatureUnit: TemperatureUnitPreference,
        language: AppLanguage,
        bundle: Bundle = .main
    ) -> CircuitBriefingInput {
        let trimmedCircuit = circuitName.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchingDays: [TrackDay]
        if trimmedCircuit.isEmpty {
            matchingDays = vehicle.trackDays
        } else {
            matchingDays = vehicle.trackDays.filter { day in
                day.circuitName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(trimmedCircuit) == .orderedSame
            }
        }

        let sortedDays = matchingDays.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date < rhs.date
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let sortedSessions = sortedDays.flatMap { day in
            day.sessions.sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt < rhs.recordedAt
                }
                if lhs.sessionNumber != rhs.sessionNumber {
                    return lhs.sessionNumber < rhs.sessionNumber
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }

        let bestCircuitLapSeconds = sortedSessions
            .compactMap { session -> Double? in
                guard let lap = session.manualBestLapSeconds, lap.isFinite, lap > 0 else {
                    return nil
                }
                return lap
            }
            .min()

        let latestHotSession = sortedSessions.last {
            isPositiveFinite($0.frontPressureHotBar) || isPositiveFinite($0.rearPressureHotBar)
        }
        let latestReturnSession = sortedSessions.last {
            isPositiveFinite($0.frontPressureReturnBar) || isPositiveFinite($0.rearPressureReturnBar)
        }

        let lastFeedbackNotes = sortedSessions.reversed().compactMap { session -> String? in
            let parts = [
                AIParsingHelpers.sanitizedOptionalText(session.riderFeedback),
                AIParsingHelpers.sanitizedOptionalText(session.setupDeltaNotes)
            ].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " • ")
        }.first

        let resolvedSetup = activeSetup ?? vehicle.activeSetupID.flatMap { activeID in
            vehicle.setups.first { $0.id == activeID }
        }
        let activeSetupName = resolvedSetup.flatMap { AIParsingHelpers.sanitizedOptionalText($0.name) }
        let activeSetupTargetsSummary = resolvedSetup.flatMap { setup in
            formattedSetupTargetsSummary(
                coldFrontBar: setup.targetColdFrontBar,
                coldRearBar: setup.targetColdRearBar,
                hotFrontBar: setup.targetHotFrontBar,
                hotRearBar: setup.targetHotRearBar,
                pressureUnit: pressureUnit,
                language: language,
                bundle: bundle
            )
        }

        let heatCycleComponents = vehicle.components
            .filter { component in
                TrackEngine.shouldCountHeatCycle(
                    category: component.category,
                    maxHeatCycles: component.maxHeatCycles,
                    isActive: component.isActive,
                    isPaused: component.isPaused
                ) && (component.maxHeatCycles != nil || component.currentHeatCycles > 0)
            }
            .sorted { lhs, rhs in
                let lhsRank = heatCycleCategoryRank(lhs.category)
                let rhsRank = heatCycleCategoryRank(rhs.category)
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        let tireHeatCyclesSummary: String?
        if heatCycleComponents.isEmpty {
            tireHeatCyclesSummary = nil
        } else {
            tireHeatCyclesSummary = heatCycleComponents.map { component in
                if let maxCycles = component.maxHeatCycles {
                    return "\(component.name): \(component.currentHeatCycles)/\(maxCycles)"
                }
                return "\(component.name): \(component.currentHeatCycles)"
            }
            .joined(separator: ", ")
        }

        let preTrackChecklist = vehicle.checklists.first { $0.phase == .preTrack }
        let uncheckedPreTrackCount = preTrackChecklist?.items.filter { !$0.isChecked }.count ?? 0

        return CircuitBriefingInput(
            vehicleName: vehicle.name,
            vehicleType: vehicle.type,
            usageUnit: vehicle.usageUnit,
            circuitName: trimmedCircuit,
            weatherCondition: weatherCondition,
            ambientTempC: ambientTempC,
            trackTempC: trackTempC,
            pressureUnit: pressureUnit,
            temperatureUnit: temperatureUnit,
            activeSetupName: activeSetupName,
            activeSetupTargetsSummary: activeSetupTargetsSummary,
            previousCircuitSessionsCount: sortedSessions.count,
            bestCircuitLapSeconds: bestCircuitLapSeconds,
            lastHotFrontBar: latestHotSession.flatMap { positiveFiniteOrNil($0.frontPressureHotBar) },
            lastHotRearBar: latestHotSession.flatMap { positiveFiniteOrNil($0.rearPressureHotBar) },
            lastReturnFrontBar: latestReturnSession.flatMap { positiveFiniteOrNil($0.frontPressureReturnBar) },
            lastReturnRearBar: latestReturnSession.flatMap { positiveFiniteOrNil($0.rearPressureReturnBar) },
            lastFeedbackNotes: lastFeedbackNotes,
            tireHeatCyclesSummary: tireHeatCyclesSummary,
            uncheckedPreTrackCount: uncheckedPreTrackCount,
            language: language
        )
    }

    // MARK: - Private Helpers

    private static func resolvedPressureUnit(
        token: String?,
        fallback: TrackEngine.PressureUnitPreference
    ) -> TrackEngine.PressureUnitPreference {
        guard let cleaned = AIParsingHelpers.sanitizedOptionalText(token)?.lowercased() else {
            return fallback
        }
        switch cleaned {
        case "psi":
            return .psi
        case "bar":
            return .bar
        default:
            return fallback
        }
    }

    private static func normalizedPressureBar(
        _ rawValue: Double?,
        unit: TrackEngine.PressureUnitPreference
    ) -> Double? {
        guard let rawValue, rawValue.isFinite, rawValue > 0 else {
            return nil
        }
        let bar = TrackEngine.convertPressureToBar(rawValue, from: unit)
        guard bar.isFinite, validPressureBarRange.contains(bar) else {
            return nil
        }
        return bar
    }

    private static func resolvedBestLapSeconds(
        lapText: String?,
        lapSeconds: Double?
    ) -> Double? {
        if let text = AIParsingHelpers.sanitizedOptionalText(lapText),
           let parsed = TrackEngine.parseLapTime(text),
           parsed.isFinite,
           validLapSecondsRange.contains(parsed) {
            return parsed
        }
        if let lapSeconds, lapSeconds.isFinite, validLapSecondsRange.contains(lapSeconds) {
            return lapSeconds
        }
        return nil
    }

    private static func sanitizeBullets(_ rawBullets: [String], limit: Int) -> [String] {
        var seen: Set<String> = []
        var sanitized: [String] = []
        for raw in rawBullets {
            guard let cleaned = AIParsingHelpers.sanitizedOptionalText(raw) else {
                continue
            }
            let dedupeKey = cleaned.lowercased()
            guard seen.insert(dedupeKey).inserted else {
                continue
            }
            sanitized.append(cleaned)
            if sanitized.count == limit {
                break
            }
        }
        return sanitized
    }

    private static func formattedPressurePair(
        frontBar: Double?,
        rearBar: Double?,
        unit: TrackEngine.PressureUnitPreference,
        language: AppLanguage,
        locale: Locale,
        bundle: Bundle
    ) -> String? {
        let frontText = positiveFiniteOrNil(frontBar).map {
            OverstintFormatters.pressure(
                fromBar: $0,
                pressureUnit: unit,
                locale: locale,
                bundle: bundle
            )
        }
        let rearText = positiveFiniteOrNil(rearBar).map {
            OverstintFormatters.pressure(
                fromBar: $0,
                pressureUnit: unit,
                locale: locale,
                bundle: bundle
            )
        }

        switch (frontText, rearText) {
        case let (f?, r?):
            return L10n.format(
                "track.briefing.pressure_pair",
                language: language,
                bundle: bundle,
                f,
                r
            )
        case let (f?, nil):
            return L10n.format(
                "track.briefing.pressure_front",
                language: language,
                bundle: bundle,
                f
            )
        case let (nil, r?):
            return L10n.format(
                "track.briefing.pressure_rear",
                language: language,
                bundle: bundle,
                r
            )
        case (nil, nil):
            return nil
        }
    }

    private static func formattedSetupTargetsSummary(
        coldFrontBar: Double?,
        coldRearBar: Double?,
        hotFrontBar: Double?,
        hotRearBar: Double?,
        pressureUnit: TrackEngine.PressureUnitPreference,
        language: AppLanguage,
        bundle: Bundle
    ) -> String? {
        let formatLocale = L10n.displayLocale(for: language)
        var segments: [String] = []

        if let coldPair = formattedPressurePair(
            frontBar: coldFrontBar,
            rearBar: coldRearBar,
            unit: pressureUnit,
            language: language,
            locale: formatLocale,
            bundle: bundle
        ) {
            let coldLabel = L10n.string("track.briefing.target.cold", language: language, bundle: bundle)
            segments.append("\(coldLabel): \(coldPair)")
        }

        if let hotPair = formattedPressurePair(
            frontBar: hotFrontBar,
            rearBar: hotRearBar,
            unit: pressureUnit,
            language: language,
            locale: formatLocale,
            bundle: bundle
        ) {
            let hotLabel = L10n.string("track.briefing.target.hot", language: language, bundle: bundle)
            segments.append("\(hotLabel): \(hotPair)")
        }

        return segments.isEmpty ? nil : segments.joined(separator: " · ")
    }

    private static func isPositiveFinite(_ value: Double?) -> Bool {
        guard let value, value.isFinite, value > 0 else {
            return false
        }
        return true
    }

    private static func positiveFiniteOrNil(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    private static func heatCycleCategoryRank(_ category: ComponentCategory) -> Int {
        switch category {
        case .tiresFront: return 0
        case .tiresRear: return 1
        case .tireSetSummer: return 2
        case .tireSetWinter: return 3
        default: return 4
        }
    }
}
