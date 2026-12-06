import Foundation
import Testing
@testable import Overstint

@Suite("GarageInsightsAI", .serialized)
struct GarageInsightsAITests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private actor InsightsCallRecorder {
        private(set) var inputs: [GarageInsightsInput] = []

        func record(_ input: GarageInsightsInput) {
            inputs.append(input)
        }

        func count() -> Int {
            inputs.count
        }

        func last() -> GarageInsightsInput? {
            inputs.last
        }
    }

    private struct MockInsightsAIService: LocalAIServiceProviding {
        let mockStatus: AIAvailabilityStatus
        let insightsResult: Result<[String], AIServiceError>
        let recorder: InsightsCallRecorder?

        init(
            mockStatus: AIAvailabilityStatus = .available,
            insightsResult: Result<[String], AIServiceError> = .success([]),
            recorder: InsightsCallRecorder? = nil
        ) {
            self.mockStatus = mockStatus
            self.insightsResult = insightsResult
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

        func generateGarageInsights(_ input: GarageInsightsInput) async throws -> [String] {
            if let recorder {
                await recorder.record(input)
            }
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return try insightsResult.get()
        }
    }

    /// Verifies that existing mocks omitting `generateGarageInsights(_:)` remain 100% source-compatible.
    private struct LegacyMockWithoutInsights: LocalAIServiceProviding {
        func availability() -> AIAvailabilityStatus { .available }
        func currentPromptLanguageInstruction(for language: AppLanguage) -> String { "" }
        func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan { SetupAdvisorPlan() }
        func parseInvoice(ocrText: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> ParsedInvoiceData { ParsedInvoiceData() }
        func parseQuickEntry(text: String, vehicleContext: AIVehicleContext, language: AppLanguage) async throws -> QuickEntryParsedData { QuickEntryParsedData() }
    }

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

    private static func makeIsolatedSuiteName() -> String {
        "com.local.overstint.tests.garageInsights.\(UUID().uuidString)"
    }

    private static func clearSuite(_ suiteName: String) {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private static func makeSampleFixtures() throws -> (
        report: AnalyticsReport,
        vehicles: [AnalyticsVehicleInput],
        vehicleID: UUID,
        referenceDate: Date
    ) {
        let referenceDate = try makeDate(year: 2026, month: 6, day: 15)
        let janDate = try makeDate(year: 2026, month: 1, day: 10)
        let mayDate = try makeDate(year: 2026, month: 5, day: 12)
        let vehicleID = UUID()

        let vehicle = AnalyticsVehicleInput(
            id: vehicleID,
            name: "Aprilia RS 660",
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 14_000,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .ordinary,
                    date: mayDate,
                    counterAtService: 14_000,
                    performedBy: .diy,
                    partsCost: 160,
                    laborCost: 0
                ),
                AnalyticsServiceLogInput(
                    category: .unexpectedRepair,
                    date: mayDate,
                    counterAtService: 14_000,
                    performedBy: .workshop,
                    partsCost: 220,
                    laborCost: 120
                )
            ],
            trackDays: [
                AnalyticsTrackDayInput(
                    date: mayDate,
                    trackUsageAmount: 180,
                    registrationCost: 250,
                    logisticsCost: 50
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 10_000, recordedAt: janDate),
                AnalyticsOdometerSample(value: 14_000, recordedAt: mayDate)
            ],
            overdueComponentNames: ["Front Brake Pads"],
            upcomingComponentNames: ["Chain & Sprockets"]
        )

        let report = AnalyticsEngine.evaluate(
            vehicles: [vehicle],
            selectedVehicleID: vehicleID,
            period: .sixMonths,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: utcCalendar
        )

        return (report, [vehicle], vehicleID, referenceDate)
    }

    private static func makeTestLocalizationBundle() throws -> (bundle: Bundle, rootURL: URL) {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintInsightsL10n-\(UUID().uuidString)", isDirectory: true)
        let enDir = rootURL.appendingPathComponent("en.lproj", isDirectory: true)
        let itDir = rootURL.appendingPathComponent("it.lproj", isDirectory: true)

        try FileManager.default.createDirectory(at: enDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: itDir, withIntermediateDirectories: true)

        let enStrings = """
        "analytics.period.3m" = "3M";
        "analytics.period.6m" = "6M";
        "analytics.period.1y" = "1Y";
        "analytics.period.all" = "All";
        "analytics.category.ordinary" = "Ordinary Maintenance";
        "analytics.category.unexpected_repair" = "Unexpected Repairs";
        "analytics.category.bureaucracy" = "Bureaucracy";
        "analytics.category.track_season" = "Track Season";
        "unit.km" = "km";
        "analytics.insight.dominant_category" = "%@ accounts for %@ of total spend (%@).";
        "analytics.insight.no_spend" = "No recorded expenses in this period yet.";
        "analytics.insight.overdue_single" = "%@ is overdue. Prioritize servicing it soon.";
        "analytics.insight.overdue_multiple" = "%lld components are overdue (%@).";
        "analytics.insight.unexpected_repairs" = "Unexpected repairs represent %@ (%@ of spend).";
        "analytics.insight.cost_per_unit" = "Real running cost is %@ / %@.";
        "analytics.insight.no_overdue" = "All active components are within normal intervals.";
        "analytics.insight.estimated_savings" = "DIY work and warranty saved an estimated %@.";
        "analytics.insight.track_share" = "Track season expenses account for %@ (%@ of total spend).";
        "analytics.insight.log_odometer_tip" = "Log regular odometer updates to compute cost per unit.";
        """

        let itStrings = """
        "analytics.period.3m" = "3M";
        "analytics.period.6m" = "6M";
        "analytics.period.1y" = "1A";
        "analytics.period.all" = "Tutto";
        "analytics.category.ordinary" = "Manutenzione Ordinaria";
        "analytics.category.unexpected_repair" = "Riparazioni Impreviste";
        "analytics.category.bureaucracy" = "Burocrazia";
        "analytics.category.track_season" = "Stagione Pista";
        "unit.km" = "km";
        "analytics.insight.dominant_category" = "%@ rappresenta il %@ della spesa totale (%@).";
        "analytics.insight.no_spend" = "Nessuna spesa registrata in questo periodo.";
        "analytics.insight.overdue_single" = "%@ risulta scaduto. Pianifica la manutenzione.";
        "analytics.insight.overdue_multiple" = "%lld componenti risultano scaduti (%@).";
        "analytics.insight.unexpected_repairs" = "Le riparazioni impreviste ammontano a %@ (%@ della spesa).";
        "analytics.insight.cost_per_unit" = "Il costo reale è %@ / %@.";
        "analytics.insight.no_overdue" = "Tutti i componenti attivi rientrano negli intervalli previsti.";
        "analytics.insight.estimated_savings" = "Fai-da-te e garanzia hanno generato un risparmio stimato di %@.";
        "analytics.insight.track_share" = "Le spese pista incidono per %@ (%@ del totale).";
        "analytics.insight.log_odometer_tip" = "Aggiorna regolarmente il contatore per il costo per unità.";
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

    @Test("Default LocalAIServiceProviding extension preserves legacy mocks")
    func legacyMockCompatibility() async {
        let legacyMock: any LocalAIServiceProviding = LegacyMockWithoutInsights()
        let input = GarageInsightsInput(periodLabel: "All", vehicleCount: 1, totalSpend: 100)
        await #expect(throws: AIServiceError.unavailable(.unknown)) {
            _ = try await legacyMock.generateGarageInsights(input)
        }
    }

    @Test("Available AI returns 2-3 sanitized insights and hits 7-day UserDefaults cache without re-querying")
    func aiGenerationAndWeeklyCacheHit() async throws {
        let suiteName = Self.makeIsolatedSuiteName()
        defer { Self.clearSuite(suiteName) }

        let fixtures = try Self.makeSampleFixtures()
        let recorder = InsightsCallRecorder()
        let mockAI = MockInsightsAIService(
            mockStatus: .available,
            insightsResult: .success([
                "  Unexpected repairs represent 43% of spend this semester.  ",
                "",
                "Unexpected repairs represent 43% of spend this semester.",
                "Front Brake Pads are overdue; schedule service soon.",
                "DIY maintenance saved an estimated €80."
            ]),
            recorder: recorder
        )
        let orchestrator = GarageInsightsAI(aiService: mockAI, defaultsSuiteName: suiteName)

        let firstResult = await orchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            locale: Locale(identifier: "en_US"),
            referenceDate: fixtures.referenceDate
        )

        let expectedSanitized = [
            "Unexpected repairs represent 43% of spend this semester.",
            "Front Brake Pads are overdue; schedule service soon.",
            "DIY maintenance saved an estimated €80."
        ]
        let firstCallCount = await recorder.count()
        #expect(firstResult.isAIGenerated == true)
        #expect(firstResult.insights == expectedSanitized)
        #expect(firstCallCount == 1)

        let lastRecorded = await recorder.last()
        let recordedInput = try #require(lastRecorded)
        let expectedOverdue = ["Front Brake Pads"]
        let expectedUpcoming = ["Chain & Sprockets"]
        #expect(recordedInput.filteredVehicleName == "Aprilia RS 660")
        #expect(recordedInput.overdueComponentNames == expectedOverdue)
        #expect(recordedInput.upcomingComponentNames == expectedUpcoming)
        #expect(recordedInput.language == .en)

        // Second call 3 days later with identical filters/data hits cache (0 extra AI calls)
        let threeDaysLater = try #require(Self.utcCalendar.date(byAdding: .day, value: 3, to: fixtures.referenceDate))
        let secondResult = await orchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            locale: Locale(identifier: "en_US"),
            referenceDate: threeDaysLater
        )
        let secondCallCount = await recorder.count()
        #expect(secondResult == firstResult)
        #expect(secondCallCount == 1)
    }

    @Test("Weekly cache expires after 7 days, respects forceRefresh, and invalidates on period, language, or spend changes")
    func cacheExpirationAndInvalidationKeys() async throws {
        let suiteName = Self.makeIsolatedSuiteName()
        defer { Self.clearSuite(suiteName) }

        let fixtures = try Self.makeSampleFixtures()
        let recorder = InsightsCallRecorder()
        let mockAI = MockInsightsAIService(
            mockStatus: .available,
            insightsResult: .success([
                "Insight one from Apple Intelligence.",
                "Insight two from Apple Intelligence."
            ]),
            recorder: recorder
        )
        let orchestrator = GarageInsightsAI(aiService: mockAI, defaultsSuiteName: suiteName)

        _ = await orchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            referenceDate: fixtures.referenceDate
        )
        let count1 = await recorder.count()
        #expect(count1 == 1)

        // 1. After 8 days (> 7 day TTL), cache expires and refreshes via AI
        let eightDaysLater = try #require(Self.utcCalendar.date(byAdding: .day, value: 8, to: fixtures.referenceDate))
        _ = await orchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            referenceDate: eightDaysLater
        )
        let count2 = await recorder.count()
        #expect(count2 == 2)

        // 2. forceRefresh == true bypasses fresh cache
        _ = await orchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            forceRefresh: true,
            referenceDate: eightDaysLater
        )
        let count3 = await recorder.count()
        #expect(count3 == 3)

        // 3. Language switch (.en -> .it) produces a distinct cache key and misses cache
        _ = await orchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .it,
            referenceDate: eightDaysLater
        )
        let count4 = await recorder.count()
        #expect(count4 == 4)

        // 4. Period change produces a distinct cache key
        let oneYearReport = AnalyticsEngine.evaluate(
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            period: .oneYear,
            includeTrackSeason: true,
            referenceDate: fixtures.referenceDate,
            calendar: Self.utcCalendar
        )
        _ = await orchestrator.generateInsights(
            report: oneYearReport,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            referenceDate: eightDaysLater
        )
        let count5 = await recorder.count()
        #expect(count5 == 5)

        // 5. Spend change produces a distinct cache key
        var modifiedVehicles = fixtures.vehicles
        modifiedVehicles[0].serviceLogs.append(
            AnalyticsServiceLogInput(
                category: .ordinary,
                date: fixtures.referenceDate,
                performedBy: .workshop,
                partsCost: 50,
                laborCost: 50
            )
        )
        let updatedSpendReport = AnalyticsEngine.evaluate(
            vehicles: modifiedVehicles,
            selectedVehicleID: fixtures.vehicleID,
            period: .sixMonths,
            includeTrackSeason: true,
            referenceDate: fixtures.referenceDate,
            calendar: Self.utcCalendar
        )
        let keyBefore = GarageInsightsAI.makeCacheKey(
            period: .sixMonths,
            selectedVehicleID: fixtures.vehicleID,
            includeTrackSeason: true,
            language: .en,
            currencyCode: "EUR",
            report: fixtures.report
        )
        let keyAfter = GarageInsightsAI.makeCacheKey(
            period: .sixMonths,
            selectedVehicleID: fixtures.vehicleID,
            includeTrackSeason: true,
            language: .en,
            currencyCode: "EUR",
            report: updatedSpendReport
        )
        #expect(keyBefore != keyAfter)
        _ = await orchestrator.generateInsights(
            report: updatedSpendReport,
            vehicles: modifiedVehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            referenceDate: eightDaysLater
        )
        let count6 = await recorder.count()
        #expect(count6 == 6)
    }

    @Test("Unavailable AI and thrown errors fall back cleanly to 2-3 localized insights in EN and IT")
    func unavailableAndErrorFallbackBilingual() async throws {
        let suiteName = Self.makeIsolatedSuiteName()
        defer { Self.clearSuite(suiteName) }

        let (testBundle, rootURL) = try Self.makeTestLocalizationBundle()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let fixtures = try Self.makeSampleFixtures()
        let unavailableRecorder = InsightsCallRecorder()
        let unavailableAI = MockInsightsAIService(
            mockStatus: .unavailable(.deviceNotEligible),
            recorder: unavailableRecorder
        )
        let unavailableOrchestrator = GarageInsightsAI(aiService: unavailableAI, defaultsSuiteName: suiteName)

        let enResult = await unavailableOrchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            locale: Locale(identifier: "en_US"),
            referenceDate: fixtures.referenceDate,
            bundle: testBundle
        )
        let itResult = await unavailableOrchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .it,
            locale: Locale(identifier: "it_IT"),
            referenceDate: fixtures.referenceDate,
            bundle: testBundle
        )

        let unavailableCalls = await unavailableRecorder.count()
        #expect(unavailableCalls == 0)
        #expect(enResult.isAIGenerated == false)
        #expect(itResult.isAIGenerated == false)
        #expect(enResult.insights.count >= 2 && enResult.insights.count <= 3)
        #expect(itResult.insights.count >= 2 && itResult.insights.count <= 3)
        #expect(enResult.insights != itResult.insights)
        let enMentionsPads = enResult.insights.contains { $0.contains("Front Brake Pads") }
        let itMentionsPads = itResult.insights.contains { $0.contains("Front Brake Pads") }
        #expect(enMentionsPads)
        #expect(itMentionsPads)
        let allEnCleaned = enResult.insights.allSatisfy { !$0.contains("%@") && !$0.contains("%lld") }
        let allItCleaned = itResult.insights.allSatisfy { !$0.contains("%@") && !$0.contains("%lld") }
        #expect(allEnCleaned)
        #expect(allItCleaned)

        // Thrown error from available AI also degrades cleanly to manual fallback
        let errorRecorder = InsightsCallRecorder()
        let failingAI = MockInsightsAIService(
            mockStatus: .available,
            insightsResult: .failure(AIServiceError.generationFailed("context overflow")),
            recorder: errorRecorder
        )
        let errorOrchestrator = GarageInsightsAI(aiService: failingAI, defaultsSuiteName: suiteName)
        let errorFallback = await errorOrchestrator.generateInsights(
            report: fixtures.report,
            vehicles: fixtures.vehicles,
            selectedVehicleID: fixtures.vehicleID,
            currencyCode: "EUR",
            language: .en,
            locale: Locale(identifier: "en_US"),
            referenceDate: fixtures.referenceDate,
            bundle: testBundle
        )
        let errorCalls = await errorRecorder.count()
        #expect(errorCalls == 1)
        #expect(errorFallback.isAIGenerated == false)
        #expect(errorFallback.insights.count >= 2 && errorFallback.insights.count <= 3)

        // Main bundle resolution produces distinct non-empty EN vs IT fallback insights
        let mainEnFallback = GarageInsightsAI.fallbackInsights(
            for: fixtures.report,
            overdueComponentNames: ["Front Brake Pads"],
            currencyCode: "EUR",
            language: .en,
            locale: Locale(identifier: "en_US"),
            bundle: .main
        )
        let mainItFallback = GarageInsightsAI.fallbackInsights(
            for: fixtures.report,
            overdueComponentNames: ["Front Brake Pads"],
            currencyCode: "EUR",
            language: .it,
            locale: Locale(identifier: "it_IT"),
            bundle: .main
        )
        #expect(mainEnFallback.count >= 2 && mainEnFallback.count <= 3)
        #expect(mainItFallback.count >= 2 && mainItFallback.count <= 3)
        #expect(mainEnFallback != mainItFallback)
    }

    @Test("Fallback insights cover zero-spend baseline and non-overdue repair/track/cost-per-unit branches")
    func fallbackInsightBranchCoverage() throws {
        let (testBundle, rootURL) = try Self.makeTestLocalizationBundle()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 15)
        let zeroReport = AnalyticsEngine.evaluate(
            vehicles: [AnalyticsVehicleInput(name: "Empty")],
            period: .all,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        let zeroInsights = GarageInsightsAI.fallbackInsights(
            for: zeroReport,
            overdueComponentNames: [],
            currencyCode: "EUR",
            language: .en,
            locale: Locale(identifier: "en_US"),
            bundle: testBundle
        )
        #expect(zeroInsights.count == 2)
        #expect(zeroInsights[0].contains("No recorded expenses"))
        #expect(zeroInsights[1].contains("normal intervals"))

        // Unexpected repair + track spend with no overdue components and no savings
        let trackDate = try Self.makeDate(year: 2026, month: 5, day: 1)
        let repairAndTrackVehicle = AnalyticsVehicleInput(
            name: "Track Bike",
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            currentCounter: 6_000,
            serviceLogs: [
                AnalyticsServiceLogInput(
                    category: .unexpectedRepair,
                    date: trackDate,
                    counterAtService: 6_000,
                    performedBy: .workshop,
                    partsCost: 300,
                    laborCost: 150
                )
            ],
            trackDays: [
                AnalyticsTrackDayInput(
                    date: trackDate,
                    trackUsageAmount: 120,
                    registrationCost: 200,
                    logisticsCost: 50
                )
            ],
            odometerLogs: [
                AnalyticsOdometerSample(value: 5_000, recordedAt: try Self.makeDate(year: 2026, month: 1, day: 1)),
                AnalyticsOdometerSample(value: 6_000, recordedAt: trackDate)
            ]
        )
        let repairReport = AnalyticsEngine.evaluate(
            vehicles: [repairAndTrackVehicle],
            period: .all,
            includeTrackSeason: true,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        let repairInsights = GarageInsightsAI.fallbackInsights(
            for: repairReport,
            overdueComponentNames: [],
            currencyCode: "USD",
            language: .en,
            locale: Locale(identifier: "en_US"),
            bundle: testBundle
        )
        let mentionsUnexpected = repairInsights.contains { $0.contains("Unexpected repairs") }
        let mentionsTrack = repairInsights.contains { $0.contains("Track season") }
        #expect(repairInsights.count == 3)
        #expect(mentionsUnexpected)
        #expect(mentionsTrack)
    }

    @Test("A model that never answers makes the insights fall back within the bound")
    func stuckModelFallsBack() async throws {
        let suiteName = Self.makeIsolatedSuiteName()
        defer { Self.clearSuite(suiteName) }

        let (testBundle, rootURL) = try Self.makeTestLocalizationBundle()
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let fixtures = try Self.makeSampleFixtures()
        let gate = OnDeviceAIGate()
        let orchestrator = GarageInsightsAI(
            aiService: StuckLocalAIService(),
            defaultsSuiteName: suiteName,
            aiTimeout: .milliseconds(200),
            aiGate: gate
        )
        let clock = ContinuousClock()

        var first: GarageInsightsResult?
        let firstElapsed = await clock.measure {
            first = await orchestrator.generateInsights(
                report: fixtures.report,
                vehicles: fixtures.vehicles,
                selectedVehicleID: fixtures.vehicleID,
                currencyCode: "EUR",
                language: .en,
                locale: Locale(identifier: "en_US"),
                forceRefresh: true,
                referenceDate: fixtures.referenceDate,
                bundle: testBundle
            )
        }
        let firstResult = try #require(first)
        #expect(firstElapsed < .seconds(5))
        #expect(firstResult.isAIGenerated == false)
        #expect(firstResult.insights.count >= 2 && firstResult.insights.count <= 3)

        let busyOrchestrator = GarageInsightsAI(
            aiService: StuckLocalAIService(),
            defaultsSuiteName: suiteName,
            aiTimeout: .seconds(30),
            aiGate: gate
        )
        var second: GarageInsightsResult?
        let secondElapsed = await clock.measure {
            second = await busyOrchestrator.generateInsights(
                report: fixtures.report,
                vehicles: fixtures.vehicles,
                selectedVehicleID: fixtures.vehicleID,
                currencyCode: "EUR",
                language: .en,
                locale: Locale(identifier: "en_US"),
                forceRefresh: true,
                referenceDate: fixtures.referenceDate,
                bundle: testBundle
            )
        }
        let secondResult = try #require(second)
        #expect(secondElapsed < .seconds(1))
        #expect(secondResult.isAIGenerated == false)
    }
}
