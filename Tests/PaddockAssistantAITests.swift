import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("PaddockAssistantAI", .serialized)
struct PaddockAssistantAITests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private actor PaddockAICallRecorder {
        struct NoteCall: Sendable, Hashable {
            let text: String
            let pressureUnit: TrackEngine.PressureUnitPreference
            let language: AppLanguage
        }

        private(set) var noteCalls: [NoteCall] = []
        private(set) var briefingInputs: [CircuitBriefingInput] = []

        func recordNote(
            text: String,
            pressureUnit: TrackEngine.PressureUnitPreference,
            language: AppLanguage
        ) {
            noteCalls.append(NoteCall(text: text, pressureUnit: pressureUnit, language: language))
        }

        func recordBriefing(_ input: CircuitBriefingInput) {
            briefingInputs.append(input)
        }

        func noteCount() -> Int {
            noteCalls.count
        }

        func lastNoteCall() -> NoteCall? {
            noteCalls.last
        }

        func briefingCount() -> Int {
            briefingInputs.count
        }

        func lastBriefingInput() -> CircuitBriefingInput? {
            briefingInputs.last
        }
    }

    private struct MockPaddockAIService: LocalAIServiceProviding {
        let mockStatus: AIAvailabilityStatus
        let noteResult: Result<PaddockSessionNoteParsedData, AIServiceError>
        let briefingResult: Result<CircuitBriefingGeneratedPayload, AIServiceError>
        let recorder: PaddockAICallRecorder?

        init(
            mockStatus: AIAvailabilityStatus = .available,
            noteResult: Result<PaddockSessionNoteParsedData, AIServiceError> = .success(PaddockSessionNoteParsedData()),
            briefingResult: Result<CircuitBriefingGeneratedPayload, AIServiceError> = .success(CircuitBriefingGeneratedPayload()),
            recorder: PaddockAICallRecorder? = nil
        ) {
            self.mockStatus = mockStatus
            self.noteResult = noteResult
            self.briefingResult = briefingResult
            self.recorder = recorder
        }

        func availability() -> AIAvailabilityStatus {
            mockStatus
        }

        func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
            AIPromptBudget.languageInstruction(for: language)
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

        func parsePaddockSessionNote(
            text: String,
            pressureUnit: TrackEngine.PressureUnitPreference,
            language: AppLanguage
        ) async throws -> PaddockSessionNoteParsedData {
            if let recorder {
                await recorder.recordNote(text: text, pressureUnit: pressureUnit, language: language)
            }
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return try noteResult.get()
        }

        func generateCircuitBriefing(_ input: CircuitBriefingInput) async throws -> CircuitBriefingGeneratedPayload {
            if let recorder {
                await recorder.recordBriefing(input)
            }
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return try briefingResult.get()
        }
    }

    /// Verifies that Phase 4–5 mocks omitting Phase 6 methods remain 100% source-compatible.
    private struct LegacyMockWithoutPaddockAssistant: LocalAIServiceProviding {
        func availability() -> AIAvailabilityStatus { .available }
        func currentPromptLanguageInstruction(for language: AppLanguage) -> String { "" }
        func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan { SetupAdvisorPlan() }
        func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData { ParsedInvoiceData() }
        func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData { QuickEntryParsedData() }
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

    private static func makeDate(year: Int, month: Int, day: Int, hour: Int = 10) throws -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: .gmt,
            year: year,
            month: month,
            day: day,
            hour: hour
        )
        return try #require(utcCalendar.date(from: components))
    }

    private static func makeTestLocalizationBundle() throws -> (bundle: Bundle, rootURL: URL) {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintPaddockL10n-\(UUID().uuidString)", isDirectory: true)
        let enDir = rootURL.appendingPathComponent("en.lproj", isDirectory: true)
        let itDir = rootURL.appendingPathComponent("it.lproj", isDirectory: true)

        try FileManager.default.createDirectory(at: enDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: itDir, withIntermediateDirectories: true)

        let enStrings = """
        "unit.bar" = "bar";
        "unit.psi" = "psi";
        "unit.celsius" = "°C";
        "unit.fahrenheit" = "°F";
        "enum.weather.sunny" = "Sunny";
        "enum.weather.cloudy" = "Cloudy";
        "enum.weather.damp" = "Damp";
        "enum.weather.wet" = "Wet";
        "track.briefing.target.cold" = "Cold";
        "track.briefing.target.hot" = "Hot";
        "track.briefing.pressure_pair" = "F %@ / R %@";
        "track.briefing.pressure_front" = "F %@";
        "track.briefing.pressure_rear" = "R %@";
        "track.briefing.fallback.circuit_default" = "Circuit";
        "track.briefing.fallback.summary_with_history_and_setup" = "%@ — %lld previous sessions recorded. Active setup: %@.";
        "track.briefing.fallback.summary_with_history" = "%@ — %lld previous sessions recorded.";
        "track.briefing.fallback.summary_first_visit_with_setup" = "%@ — first logged visit. Active setup: %@.";
        "track.briefing.fallback.summary_first_visit" = "%@ — first logged visit. Log pressures and notes after Session 1.";
        "track.briefing.fallback.pressures_hot_return" = "last hot %@, return %@";
        "track.briefing.fallback.pressures_hot_only" = "last hot %@";
        "track.briefing.fallback.pressures_return_only" = "last return %@";
        "track.briefing.fallback.bullet_telemetry_lap_pressures" = "Best circuit lap %@ (%@).";
        "track.briefing.fallback.bullet_telemetry_lap_only" = "Best circuit lap %@. Log hot and return pressures to refine targets.";
        "track.briefing.fallback.bullet_telemetry_pressures_only" = "Recent circuit pressures: %@.";
        "track.briefing.fallback.bullet_baseline_reminder" = "No previous sessions logged here yet — start from cold target pressures and verify return delta.";
        "track.briefing.fallback.bullet_setup_with_targets" = "Active setup %@ — targets: %@.";
        "track.briefing.fallback.bullet_setup_only" = "Active setup %@ — review suspension clicks and gearing before rolling out.";
        "track.briefing.fallback.bullet_targets_only" = "Target tire pressures: %@.";
        "track.briefing.fallback.bullet_heat_cycles" = "Tire heat cycles: %@.";
        "track.briefing.fallback.bullet_checklist_pending" = "Track Ready checklist has %lld unchecked items — complete safety and torque checks first.";
        "track.briefing.fallback.bullet_last_feedback" = "Last session note: %@";
        "track.briefing.fallback.bullet_conditions_full" = "Track conditions: %@ (ambient %@, track %@).";
        "track.briefing.fallback.bullet_conditions_ambient" = "Track conditions: %@ (ambient %@).";
        "track.briefing.fallback.bullet_conditions_track" = "Track conditions: %@ (track %@).";
        "track.briefing.fallback.bullet_conditions_weather" = "Forecast weather: %@ — recheck tire temperatures and pressures after the opening stint.";
        """

        let itStrings = """
        "unit.bar" = "bar";
        "unit.psi" = "psi";
        "unit.celsius" = "°C";
        "unit.fahrenheit" = "°F";
        "enum.weather.sunny" = "Soleggiato";
        "enum.weather.cloudy" = "Nuvoloso";
        "enum.weather.damp" = "Umido";
        "enum.weather.wet" = "Bagnato";
        "track.briefing.target.cold" = "Freddo";
        "track.briefing.target.hot" = "Caldo";
        "track.briefing.pressure_pair" = "Ant %@ / Post %@";
        "track.briefing.pressure_front" = "Ant %@";
        "track.briefing.pressure_rear" = "Post %@";
        "track.briefing.fallback.circuit_default" = "Circuito";
        "track.briefing.fallback.summary_with_history_and_setup" = "%@ — %lld turni precedenti registrati. Assetto attivo: %@.";
        "track.briefing.fallback.summary_with_history" = "%@ — %lld turni precedenti registrati.";
        "track.briefing.fallback.summary_first_visit_with_setup" = "%@ — prima uscita registrata. Assetto attivo: %@.";
        "track.briefing.fallback.summary_first_visit" = "%@ — prima uscita registrata. Registra pressioni e sensazioni dopo il Turno 1.";
        "track.briefing.fallback.pressures_hot_return" = "ultime a caldo %@, rientro %@";
        "track.briefing.fallback.pressures_hot_only" = "ultime a caldo %@";
        "track.briefing.fallback.pressures_return_only" = "ultime al rientro %@";
        "track.briefing.fallback.bullet_telemetry_lap_pressures" = "Miglior giro su questo circuito %@ (%@).";
        "track.briefing.fallback.bullet_telemetry_lap_only" = "Miglior giro su questo circuito %@. Registra pressioni a caldo e al rientro per affinare i target.";
        "track.briefing.fallback.bullet_telemetry_pressures_only" = "Pressioni recenti su questo circuito: %@.";
        "track.briefing.fallback.bullet_baseline_reminder" = "Nessun turno precedente qui: parti dalle pressioni a freddo target e verifica il delta al rientro.";
        "track.briefing.fallback.bullet_setup_with_targets" = "Assetto attivo %@ — target: %@.";
        "track.briefing.fallback.bullet_setup_only" = "Assetto attivo %@ — verifica i click delle sospensioni e i rapporti prima di entrare.";
        "track.briefing.fallback.bullet_targets_only" = "Pressioni pneumatici target: %@.";
        "track.briefing.fallback.bullet_heat_cycles" = "Cicli termici gomme: %@.";
        "track.briefing.fallback.bullet_checklist_pending" = "La checklist Pronto Pista ha %lld voci da completare — esegui prima i controlli di sicurezza e coppie.";
        "track.briefing.fallback.bullet_last_feedback" = "Nota ultimo turno: %@";
        "track.briefing.fallback.bullet_conditions_full" = "Condizioni pista: %@ (aria %@, asfalto %@).";
        "track.briefing.fallback.bullet_conditions_ambient" = "Condizioni pista: %@ (aria %@).";
        "track.briefing.fallback.bullet_conditions_track" = "Condizioni pista: %@ (asfalto %@).";
        "track.briefing.fallback.bullet_conditions_weather" = "Meteo previsto: %@ — ricontrolla temperature e pressioni dopo il primo turno.";
        """

        try enStrings.write(
            to: enDir.appendingPathComponent("Localizable.strings"),
            atomically: true,
            encoding: .utf8
        )
        try itStrings.write(
            to: itDir.appendingPathComponent("Localizable.strings"),
            atomically: true,
            encoding: .utf8
        )

        let bundle = try #require(Bundle(url: rootURL))
        return (bundle, rootURL)
    }

    @Test("Default LocalAIServiceProviding stubs preserve Phase 4-5 mocks and LocalAIService handles unavailability")
    func legacyMockCompatibilityAndSimulatorAvailability() async {
        let legacyMock: any LocalAIServiceProviding = LegacyMockWithoutPaddockAssistant()
        let briefingInput = CircuitBriefingInput(vehicleName: "RS 660", circuitName: "Misano")

        await #expect(throws: AIServiceError.unavailable(.unknown)) {
            _ = try await legacyMock.parsePaddockSessionNote(
                text: "2.1 / 1.85 bar",
                pressureUnit: .bar,
                language: .en
            )
        }
        await #expect(throws: AIServiceError.unavailable(.unknown)) {
            _ = try await legacyMock.generateCircuitBriefing(briefingInput)
        }

        let liveService = LocalAIService.shared
        let liveStatus = liveService.availability()
        if case .unavailable(let expectedReason) = liveStatus {
            await #expect(throws: AIServiceError.unavailable(expectedReason)) {
                _ = try await liveService.parsePaddockSessionNote(
                    text: "2.2 / 1.9 bar, 1:58.40",
                    pressureUnit: .bar,
                    language: .en
                )
            }
            await #expect(throws: AIServiceError.unavailable(expectedReason)) {
                _ = try await liveService.generateCircuitBriefing(briefingInput)
            }
        }
    }

    @Test("Paddock note parsing handles bar, psi conversion, lap-time extraction, and pressure clamping")
    func sessionNoteParsingUnitsLapTimeAndClamping() async throws {
        // 1. Bar note with hot/return pressures and lap time string
        let barRecorder = PaddockAICallRecorder()
        let barParsed = PaddockSessionNoteParsedData(
            frontPressureHot: 2.1,
            rearPressureHot: 1.85,
            frontPressureReturn: 2.35,
            rearPressureReturn: 2.0,
            pressureUnitToken: "bar",
            bestLapText: "1:58.42",
            bestLapSeconds: 999.0, // bestLapText takes precedence
            riderFeedback: "  Front feels planted on corner entry  ",
            setupDeltaNotes: "  +2 clicks compression  "
        )
        let barAI = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                noteResult: .success(barParsed),
                recorder: barRecorder
            )
        )

        let barPrefill = try await barAI.parseSessionNote(
            text: "  2.1 / 1.85 bar, return 2.35 / 2.0, 1:58.42, front feels planted  ",
            pressureUnit: .bar,
            language: .en
        )

        let recordedBar = try #require(await barRecorder.lastNoteCall())
        #expect(recordedBar.text == "2.1 / 1.85 bar, return 2.35 / 2.0, 1:58.42, front feels planted")
        #expect(recordedBar.pressureUnit == .bar)
        #expect(recordedBar.language == .en)

        let barFrontHot = try #require(barPrefill.frontPressureHotBar)
        let barRearHot = try #require(barPrefill.rearPressureHotBar)
        let barFrontReturn = try #require(barPrefill.frontPressureReturnBar)
        let barRearReturn = try #require(barPrefill.rearPressureReturnBar)
        let barBestLap = try #require(barPrefill.manualBestLapSeconds)
        #expect(abs(barFrontHot - 2.1) < 1e-6)
        #expect(abs(barRearHot - 1.85) < 1e-6)
        #expect(abs(barFrontReturn - 2.35) < 1e-6)
        #expect(abs(barRearReturn - 2.0) < 1e-6)
        #expect(abs(barBestLap - 118.42) < 1e-6)
        #expect(barPrefill.riderFeedback == "Front feels planted on corner entry")
        #expect(barPrefill.setupDeltaNotes == "+2 clicks compression")

        // 2. PSI note converts accurately to canonical bar (both via default .psi and explicit "psi" token)
        let psiParsed = PaddockSessionNoteParsedData(
            frontPressureHot: 30.5,
            rearPressureHot: 26.8,
            frontPressureReturn: 33.0,
            rearPressureReturn: 29.0,
            pressureUnitToken: "PSI",
            bestLapText: nil,
            bestLapSeconds: 117.65,
            riderFeedback: "Buon grip in uscita di curva",
            setupDeltaNotes: nil
        )
        let psiAI = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                noteResult: .success(psiParsed)
            )
        )

        // Even if default unit is .bar, explicit "PSI" token triggers psi -> bar conversion.
        let psiPrefill = try await psiAI.parseSessionNote(
            text: "30.5 / 26.8 psi, rientro 33 / 29 psi, best 117.65s",
            pressureUnit: .bar,
            language: .it
        )

        let expectedFrontHotBar = 30.5 / TrackEngine.barToPsiFactor
        let expectedRearHotBar = 26.8 / TrackEngine.barToPsiFactor
        let expectedFrontReturnBar = 33.0 / TrackEngine.barToPsiFactor
        let expectedRearReturnBar = 29.0 / TrackEngine.barToPsiFactor
        let psiFrontHot = try #require(psiPrefill.frontPressureHotBar)
        let psiRearHot = try #require(psiPrefill.rearPressureHotBar)
        let psiFrontReturn = try #require(psiPrefill.frontPressureReturnBar)
        let psiRearReturn = try #require(psiPrefill.rearPressureReturnBar)
        let psiBestLap = try #require(psiPrefill.manualBestLapSeconds)
        #expect(abs(psiFrontHot - expectedFrontHotBar) < 1e-9)
        #expect(abs(psiRearHot - expectedRearHotBar) < 1e-9)
        #expect(abs(psiFrontReturn - expectedFrontReturnBar) < 1e-9)
        #expect(abs(psiRearReturn - expectedRearReturnBar) < 1e-9)
        #expect(abs(psiBestLap - 117.65) < 1e-6)
        #expect(psiPrefill.riderFeedback == "Buon grip in uscita di curva")

        // Implicit .psi preference when pressureUnitToken is nil
        let implicitPsiPrefill = PaddockAssistantAI.makeSessionPrefill(
            from: PaddockSessionNoteParsedData(frontPressureHot: 31.0, rearPressureHot: 27.0),
            defaultPressureUnit: .psi,
            originalText: "31 / 27"
        )
        let implicitFrontHot = try #require(implicitPsiPrefill.frontPressureHotBar)
        #expect(abs(implicitFrontHot - (31.0 / TrackEngine.barToPsiFactor)) < 1e-9)

        // 3. Out-of-range pressure clamping (valid canonical range 0.5...5.0 bar) & invalid lap times
        let outOfRangePrefill = PaddockAssistantAI.makeSessionPrefill(
            from: PaddockSessionNoteParsedData(
                frontPressureHot: 0.1,
                rearPressureHot: 12.0,
                frontPressureReturn: 0.5,
                rearPressureReturn: 5.0,
                pressureUnitToken: "bar",
                bestLapText: "1:65.00",
                bestLapSeconds: 0.25,
                riderFeedback: "Tested edges"
            ),
            defaultPressureUnit: .bar,
            originalText: "Edge check"
        )
        #expect(outOfRangePrefill.frontPressureHotBar == nil)
        #expect(outOfRangePrefill.rearPressureHotBar == nil)
        #expect(outOfRangePrefill.frontPressureReturnBar == 0.5)
        #expect(outOfRangePrefill.rearPressureReturnBar == 5.0)
        #expect(outOfRangePrefill.manualBestLapSeconds == nil)
        #expect(outOfRangePrefill.riderFeedback == "Tested edges")
    }

    @Test("Paddock note parsing handles empty input, unavailability, errors, and empty extracted fallback")
    func sessionNoteErrorsAndEmptyExtractionFallback() async throws {
        let recorder = PaddockAICallRecorder()
        let emptyPrefillAI = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                noteResult: .success(PaddockSessionNoteParsedData()),
                recorder: recorder
            )
        )

        await #expect(throws: AIServiceError.emptyInput) {
            _ = try await emptyPrefillAI.parseSessionNote(
                text: "   \n\t ",
                pressureUnit: .bar,
                language: .en
            )
        }
        let callsAfterEmpty = await recorder.noteCount()
        #expect(callsAfterEmpty == 0)

        // When AI extracts zero structured fields, trimmed original text becomes riderFeedback.
        let fallbackFeedback = try await emptyPrefillAI.parseSessionNote(
            text: "   Front chattering into Turn 3 over bumps   ",
            pressureUnit: .bar,
            language: .en
        )
        #expect(fallbackFeedback.frontPressureHotBar == nil)
        #expect(fallbackFeedback.rearPressureHotBar == nil)
        #expect(fallbackFeedback.manualBestLapSeconds == nil)
        #expect(fallbackFeedback.setupDeltaNotes == nil)
        #expect(fallbackFeedback.riderFeedback == "Front chattering into Turn 3 over bumps")

        // Unavailable AI throws immediately without calling underlying service.
        let unavailableRecorder = PaddockAICallRecorder()
        let unavailableAI = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .unavailable(.modelNotReady),
                recorder: unavailableRecorder
            )
        )
        #expect(unavailableAI.availability() == .unavailable(.modelNotReady))

        await #expect(throws: AIServiceError.unavailable(.modelNotReady)) {
            _ = try await unavailableAI.parseSessionNote(
                text: "2.1 / 1.9 bar",
                pressureUnit: .bar,
                language: .it
            )
        }
        let unavailableCalls = await unavailableRecorder.noteCount()
        #expect(unavailableCalls == 0)

        // Thrown AI generation errors propagate cleanly.
        let failingAI = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                noteResult: .failure(.guardrailViolation)
            )
        )
        await #expect(throws: AIServiceError.guardrailViolation) {
            _ = try await failingAI.parseSessionNote(
                text: "2.2 bar front",
                pressureUnit: .bar,
                language: .en
            )
        }
    }

    @Test("Pre-circuit briefing covers AI happy path and bilingual EN/IT offline fallbacks")
    func preCircuitBriefingAIAndBilingualFallbacks() async throws {
        let (testBundle, rootURL) = try Self.makeTestLocalizationBundle()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let referenceDate = try Self.makeDate(year: 2026, month: 7, day: 18)
        let enInput = CircuitBriefingInput(
            vehicleName: "Aprilia RSV4",
            vehicleType: .motorcycle,
            usageUnit: .kilometers,
            circuitName: "Misano",
            weatherCondition: .sunny,
            ambientTempC: 27,
            trackTempC: 42,
            pressureUnit: .bar,
            temperatureUnit: .celsius,
            activeSetupName: "Misano Dry",
            activeSetupTargetsSummary: "Cold: F 2.1 bar / R 1.7 bar",
            previousCircuitSessionsCount: 4,
            bestCircuitLapSeconds: 102.85,
            lastHotFrontBar: 2.3,
            lastHotRearBar: 1.9,
            lastReturnFrontBar: 2.35,
            lastReturnRearBar: 1.95,
            lastFeedbackNotes: "Strong exit drive",
            tireHeatCyclesSummary: "Front Slick: 4/16, Rear Slick: 4/12",
            uncheckedPreTrackCount: 3,
            language: .en
        )

        // 1. AI happy path sanitizes summary & deduplicates bullets up to 4
        let aiRecorder = PaddockAICallRecorder()
        let aiService = MockPaddockAIService(
            mockStatus: .available,
            briefingResult: .success(
                CircuitBriefingGeneratedPayload(
                    summary: "  Ready for Misano with Misano Dry setup.  ",
                    bulletPoints: [
                        "Target 2.3 bar front hot on warmers.",
                        "",
                        "Target 2.3 bar front hot on warmers.",
                        "Front tire is at 4/16 heat cycles.",
                        "Complete 3 remaining Track Ready checks."
                    ]
                )
            ),
            recorder: aiRecorder
        )
        let assistant = PaddockAssistantAI(aiService: aiService)

        let aiResult = await assistant.generateCircuitBriefing(
            input: enInput,
            locale: Locale(identifier: "en_US"),
            referenceDate: referenceDate,
            bundle: testBundle
        )
        let aiCalls = await aiRecorder.briefingCount()
        let recordedInput = try #require(await aiRecorder.lastBriefingInput())
        let expectedBullets = [
            "Target 2.3 bar front hot on warmers.",
            "Front tire is at 4/16 heat cycles.",
            "Complete 3 remaining Track Ready checks."
        ]
        #expect(aiCalls == 1)
        #expect(recordedInput == enInput)
        #expect(aiResult.isAIGenerated == true)
        #expect(aiResult.generatedAt == referenceDate)
        #expect(aiResult.summary == "Ready for Misano with Misano Dry setup.")
        #expect(aiResult.bulletPoints == expectedBullets)

        // 2. Unavailable AI degrades gracefully to distinct localized EN & IT fallbacks
        let unavailableRecorder = PaddockAICallRecorder()
        let unavailableAssistant = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .unavailable(.appleIntelligenceNotEnabled),
                recorder: unavailableRecorder
            )
        )
        let itInput = CircuitBriefingInput(
            vehicleName: enInput.vehicleName,
            vehicleType: enInput.vehicleType,
            usageUnit: enInput.usageUnit,
            circuitName: enInput.circuitName,
            weatherCondition: enInput.weatherCondition,
            ambientTempC: enInput.ambientTempC,
            trackTempC: enInput.trackTempC,
            pressureUnit: .psi,
            temperatureUnit: .celsius,
            activeSetupName: enInput.activeSetupName,
            activeSetupTargetsSummary: "Freddo: Ant 30.5 psi / Post 24.7 psi",
            previousCircuitSessionsCount: enInput.previousCircuitSessionsCount,
            bestCircuitLapSeconds: enInput.bestCircuitLapSeconds,
            lastHotFrontBar: enInput.lastHotFrontBar,
            lastHotRearBar: enInput.lastHotRearBar,
            lastReturnFrontBar: enInput.lastReturnFrontBar,
            lastReturnRearBar: enInput.lastReturnRearBar,
            lastFeedbackNotes: enInput.lastFeedbackNotes,
            tireHeatCyclesSummary: enInput.tireHeatCyclesSummary,
            uncheckedPreTrackCount: enInput.uncheckedPreTrackCount,
            language: .it
        )

        let enOffline = await unavailableAssistant.generateCircuitBriefing(
            input: enInput,
            locale: Locale(identifier: "en_US"),
            referenceDate: referenceDate,
            bundle: testBundle
        )
        let itOffline = await unavailableAssistant.generateCircuitBriefing(
            input: itInput,
            locale: Locale(identifier: "it_IT"),
            referenceDate: referenceDate,
            bundle: testBundle
        )

        let offlineCalls = await unavailableRecorder.briefingCount()
        #expect(offlineCalls == 0)
        #expect(enOffline.isAIGenerated == false)
        #expect(itOffline.isAIGenerated == false)
        #expect(enOffline.summary != itOffline.summary)
        #expect(enOffline.bulletPoints != itOffline.bulletPoints)
        #expect(enOffline.bulletPoints.count == 4)
        #expect(itOffline.bulletPoints.count == 4)
        #expect(enOffline.summary.contains("Misano"))
        #expect(enOffline.summary.contains("4"))
        #expect(itOffline.summary.contains("Misano"))
        #expect(itOffline.summary.contains("4"))
        #expect(enOffline.bulletPoints[0].contains("1:42.85"))
        #expect(enOffline.bulletPoints[0].contains("bar"))
        #expect(itOffline.bulletPoints[0].contains("1:42.85"))
        #expect(itOffline.bulletPoints[0].contains("psi"))
        #expect(enOffline.bulletPoints[2].contains("4/16"))
        #expect(enOffline.bulletPoints[3].contains("3"))
        #expect(itOffline.bulletPoints[3].contains("3"))

        let enClean = enOffline.bulletPoints.allSatisfy { !$0.contains("%@") && !$0.contains("%lld") }
        let itClean = itOffline.bulletPoints.allSatisfy { !$0.contains("%@") && !$0.contains("%lld") }
        #expect(enClean)
        #expect(itClean)

        // 3. Thrown error from available AI degrades gracefully to offline fallback
        let errorRecorder = PaddockAICallRecorder()
        let errorAssistant = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                briefingResult: .failure(.generationFailed("timeout")),
                recorder: errorRecorder
            )
        )
        let errorFallback = await errorAssistant.generateCircuitBriefing(
            input: enInput,
            locale: Locale(identifier: "en_US"),
            referenceDate: referenceDate,
            bundle: testBundle
        )
        let errorCalls = await errorRecorder.briefingCount()
        #expect(errorCalls == 1)
        #expect(errorFallback.isAIGenerated == false)
        #expect(errorFallback.summary == enOffline.summary)
        #expect(errorFallback.bulletPoints == enOffline.bulletPoints)

        // 3b. Empty AI payload degrades to offline fallback; single-bullet AI payload tops up to 2 bullets
        let emptyPayloadAssistant = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                briefingResult: .success(CircuitBriefingGeneratedPayload(summary: "   ", bulletPoints: []))
            )
        )
        let emptyPayloadResult = await emptyPayloadAssistant.generateCircuitBriefing(
            input: enInput,
            locale: Locale(identifier: "en_US"),
            referenceDate: referenceDate,
            bundle: testBundle
        )
        #expect(emptyPayloadResult.isAIGenerated == false)
        #expect(emptyPayloadResult.summary == enOffline.summary)

        let singleBulletAssistant = PaddockAssistantAI(
            aiService: MockPaddockAIService(
                mockStatus: .available,
                briefingResult: .success(
                    CircuitBriefingGeneratedPayload(
                        summary: "Quick briefing for Misano.",
                        bulletPoints: ["Watch turn 1 braking bump."]
                    )
                )
            )
        )
        let singleBulletResult = await singleBulletAssistant.generateCircuitBriefing(
            input: enInput,
            locale: Locale(identifier: "en_US"),
            referenceDate: referenceDate,
            bundle: testBundle
        )
        #expect(singleBulletResult.isAIGenerated == true)
        #expect(singleBulletResult.bulletPoints.count == 2)
        #expect(singleBulletResult.bulletPoints.first == "Watch turn 1 braking bump.")

        // 4. First-visit baseline offline briefing (0 sessions, no setup, no heat cycles) still yields >= 2 localized bullets
        let firstVisitInput = CircuitBriefingInput(
            vehicleName: "GR Yaris",
            vehicleType: .car,
            usageUnit: .kilometers,
            circuitName: "Imola",
            weatherCondition: .damp,
            ambientTempC: 18,
            trackTempC: 22,
            pressureUnit: .bar,
            temperatureUnit: .fahrenheit,
            language: .en
        )
        let firstVisitPayload = PaddockAssistantAI.fallbackCircuitBriefing(
            for: firstVisitInput,
            locale: Locale(identifier: "en_US"),
            bundle: testBundle
        )
        #expect(firstVisitPayload.summary.contains("Imola"))
        #expect(firstVisitPayload.bulletPoints.count == 2)
        #expect(firstVisitPayload.bulletPoints[1].contains("°F"))
    }

    @MainActor
    @Test("makeCircuitBriefingInput extracts SwiftData circuit telemetry, setup targets, tire heat cycles, and checklist count")
    func makeCircuitBriefingInputExtraction() throws {
        let (testBundle, rootURL) = try Self.makeTestLocalizationBundle()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Aprilia RSV4",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            brand: "Aprilia",
            model: "RSV4",
            year: 2025,
            usageUnit: .kilometers,
            currentCounter: 6_200
        )
        context.insert(vehicle)

        let roadBaseline = VehicleSetup(
            vehicle: vehicle,
            name: "Road Baseline",
            isRoadBaseline: true,
            targetColdFrontBar: 2.3,
            targetColdRearBar: 2.5
        )
        let misanoSetup = VehicleSetup(
            vehicle: vehicle,
            name: "Misano Dry",
            circuitName: "Misano",
            isRoadBaseline: false,
            targetColdFrontBar: 2.1,
            targetColdRearBar: 1.7,
            targetHotFrontBar: 2.3,
            targetHotRearBar: 1.9
        )
        context.insert(roadBaseline)
        context.insert(misanoSetup)
        vehicle.setups = [roadBaseline, misanoSetup]
        vehicle.activeSetupID = misanoSetup.id

        let frontTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Front Slick",
            category: .tiresFront,
            maxHeatCycles: 16,
            currentHeatCycles: 4,
            isActive: true
        )
        let rearTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rear Slick",
            category: .tiresRear,
            maxHeatCycles: 12,
            currentHeatCycles: 4,
            isActive: true
        )
        let pausedTire = MaintenanceComponent(
            vehicle: vehicle,
            name: "Rain Rear",
            category: .tiresRear,
            isPaused: true,
            maxHeatCycles: 10,
            currentHeatCycles: 2,
            isActive: true
        )
        context.insert(frontTire)
        context.insert(rearTire)
        context.insert(pausedTire)
        vehicle.components = [frontTire, rearTire, pausedTire]

        let preTrackChecklist = TrackChecklist(
            vehicle: vehicle,
            title: "Track Ready",
            phase: .preTrack
        )
        let item1 = ChecklistItem(checklist: preTrackChecklist, title: "Axle nut", torqueSpecNm: "120 Nm", isChecked: true, sortOrder: 0)
        let item2 = ChecklistItem(checklist: preTrackChecklist, title: "Pinch bolts", torqueSpecNm: "25 Nm", isChecked: false, sortOrder: 1)
        let item3 = ChecklistItem(checklist: preTrackChecklist, title: "Chain slack", isChecked: false, sortOrder: 2)
        preTrackChecklist.items = [item1, item2, item3]

        let postTrackChecklist = TrackChecklist(
            vehicle: vehicle,
            title: "Back to Road",
            phase: .postTrack
        )
        let postItem = ChecklistItem(checklist: postTrackChecklist, title: "Mirrors", isChecked: false, sortOrder: 0)
        postTrackChecklist.items = [postItem]

        context.insert(preTrackChecklist)
        context.insert(postTrackChecklist)
        vehicle.checklists = [preTrackChecklist, postTrackChecklist]

        let earlierDate = try Self.makeDate(year: 2026, month: 5, day: 10, hour: 10)
        let laterDate = try Self.makeDate(year: 2026, month: 6, day: 12, hour: 14)
        let mugelloDate = try Self.makeDate(year: 2026, month: 6, day: 20, hour: 11)

        let misanoDay1 = TrackDay(vehicle: vehicle, circuitName: "Misano", date: earlierDate)
        let session1 = TrackSession(
            trackDay: misanoDay1,
            sessionNumber: 1,
            recordedAt: earlierDate,
            frontPressureHotBar: 2.25,
            rearPressureHotBar: 1.85,
            frontPressureReturnBar: 2.30,
            rearPressureReturnBar: 1.90,
            manualBestLapSeconds: 104.25,
            countedAsHeatCycle: true,
            riderFeedback: "Initial scrub"
        )
        misanoDay1.sessions = [session1]

        let misanoDay2 = TrackDay(vehicle: vehicle, circuitName: "  misano  ", date: laterDate)
        let session2 = TrackSession(
            trackDay: misanoDay2,
            sessionNumber: 2,
            recordedAt: laterDate,
            frontPressureHotBar: 2.32,
            rearPressureHotBar: 1.92,
            frontPressureReturnBar: 2.38,
            rearPressureReturnBar: 1.98,
            manualBestLapSeconds: 102.80,
            countedAsHeatCycle: true,
            riderFeedback: "Front stable under braking",
            setupDeltaNotes: "+1 click preload"
        )
        misanoDay2.sessions = [session2]

        let mugelloDay = TrackDay(vehicle: vehicle, circuitName: "Mugello", date: mugelloDate)
        let mugelloSession = TrackSession(
            trackDay: mugelloDay,
            sessionNumber: 1,
            recordedAt: mugelloDate,
            frontPressureHotBar: 2.4,
            rearPressureHotBar: 2.0,
            manualBestLapSeconds: 98.10
        )
        mugelloDay.sessions = [mugelloSession]

        context.insert(misanoDay1)
        context.insert(misanoDay2)
        context.insert(mugelloDay)
        vehicle.trackDays = [misanoDay1, misanoDay2, mugelloDay]
        try context.save()

        let input = PaddockAssistantAI.makeCircuitBriefingInput(
            for: vehicle,
            circuitName: "Misano",
            weatherCondition: .sunny,
            ambientTempC: 26,
            trackTempC: 41,
            activeSetup: nil, // Falls back to vehicle.activeSetupID
            pressureUnit: .bar,
            temperatureUnit: .celsius,
            language: .en,
            bundle: testBundle
        )

        #expect(input.vehicleName == "Aprilia RSV4")
        #expect(input.circuitName == "Misano")
        #expect(input.previousCircuitSessionsCount == 2)
        #expect(input.bestCircuitLapSeconds == 102.80)
        #expect(input.lastHotFrontBar == 2.32)
        #expect(input.lastHotRearBar == 1.92)
        #expect(input.lastReturnFrontBar == 2.38)
        #expect(input.lastReturnRearBar == 1.98)
        #expect(input.lastFeedbackNotes == "Front stable under braking • +1 click preload")
        #expect(input.activeSetupName == "Misano Dry")
        let targetsSummary = try #require(input.activeSetupTargetsSummary)
        #expect(targetsSummary.contains("Cold:"))
        #expect(targetsSummary.contains("Hot:"))
        #expect(targetsSummary.contains("bar"))
        #expect(input.tireHeatCyclesSummary == "Front Slick: 4/16, Rear Slick: 4/12")
        #expect(input.uncheckedPreTrackCount == 2)

        // Verify PSI unit formatting on activeSetupTargetsSummary
        let psiInput = PaddockAssistantAI.makeCircuitBriefingInput(
            for: vehicle,
            circuitName: "Misano",
            activeSetup: misanoSetup,
            pressureUnit: .psi,
            temperatureUnit: .fahrenheit,
            language: .it,
            bundle: testBundle
        )
        let psiTargets = try #require(psiInput.activeSetupTargetsSummary)
        #expect(psiTargets.contains("Freddo:"))
        #expect(psiTargets.contains("Caldo:"))
        #expect(psiTargets.contains("psi"))
    }

    @Test("A model that never answers makes the paddock note time out and a busy gate answers at once")
    func stuckModelNoteTimesOut() async throws {
        let gate = OnDeviceAIGate()
        let assistant = PaddockAssistantAI(
            aiService: StuckLocalAIService(),
            aiTimeout: .milliseconds(200),
            noteGate: gate
        )
        let clock = ContinuousClock()

        let firstElapsed = await clock.measure {
            await #expect(throws: AIServiceError.timedOut) {
                _ = try await assistant.parseSessionNote(
                    text: "TEST anteriore 2.1 posteriore 1.9",
                    pressureUnit: .bar,
                    language: .it
                )
            }
        }
        #expect(firstElapsed < .seconds(5))

        let busyAssistant = PaddockAssistantAI(
            aiService: StuckLocalAIService(),
            aiTimeout: .seconds(30),
            noteGate: gate
        )
        let secondElapsed = await clock.measure {
            await #expect(throws: AIServiceError.timedOut) {
                _ = try await busyAssistant.parseSessionNote(
                    text: "TEST anteriore 2.1 posteriore 1.9",
                    pressureUnit: .bar,
                    language: .it
                )
            }
        }
        #expect(secondElapsed < .seconds(1))

        let emptyAssistant = PaddockAssistantAI(
            aiService: StuckLocalAIService(),
            aiTimeout: .milliseconds(200),
            noteGate: OnDeviceAIGate()
        )
        await #expect(throws: AIServiceError.emptyInput) {
            _ = try await emptyAssistant.parseSessionNote(
                text: "  ",
                pressureUnit: .bar,
                language: .it
            )
        }
    }

    @Test("A model that never answers makes the circuit briefing fall back within the bound")
    func stuckModelBriefingFallsBack() async throws {
        let (testBundle, rootURL) = try Self.makeTestLocalizationBundle()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let referenceDate = try Self.makeDate(year: 2026, month: 7, day: 18)
        let input = CircuitBriefingInput(
            vehicleName: "Aprilia RSV4",
            vehicleType: .motorcycle,
            usageUnit: .kilometers,
            circuitName: "Misano",
            weatherCondition: .sunny,
            ambientTempC: 27,
            trackTempC: 42,
            pressureUnit: .bar,
            temperatureUnit: .celsius,
            previousCircuitSessionsCount: 4,
            language: .en
        )
        let locale = Locale(identifier: "en_US")
        let expected = PaddockAssistantAI.fallbackCircuitBriefing(
            for: input,
            locale: locale,
            bundle: testBundle
        )

        let gate = OnDeviceAIGate()
        let assistant = PaddockAssistantAI(
            aiService: StuckLocalAIService(),
            aiTimeout: .milliseconds(200),
            briefingGate: gate
        )
        let clock = ContinuousClock()

        var first: CircuitBriefingResult?
        let firstElapsed = await clock.measure {
            first = await assistant.generateCircuitBriefing(
                input: input,
                locale: locale,
                referenceDate: referenceDate,
                bundle: testBundle
            )
        }
        let firstResult = try #require(first)
        #expect(firstElapsed < .seconds(5))
        #expect(firstResult.isAIGenerated == false)
        #expect(firstResult.summary == expected.summary)
        #expect(firstResult.bulletPoints == expected.bulletPoints)

        let busyAssistant = PaddockAssistantAI(
            aiService: StuckLocalAIService(),
            aiTimeout: .seconds(30),
            briefingGate: gate
        )
        var second: CircuitBriefingResult?
        let secondElapsed = await clock.measure {
            second = await busyAssistant.generateCircuitBriefing(
                input: input,
                locale: locale,
                referenceDate: referenceDate,
                bundle: testBundle
            )
        }
        let secondResult = try #require(second)
        #expect(secondElapsed < .seconds(1))
        #expect(secondResult.isAIGenerated == false)
        #expect(secondResult.summary == expected.summary)
        #expect(secondResult.bulletPoints == expected.bulletPoints)
    }
}
