import Foundation
import SwiftData
import Testing
@testable import Overstint

@Suite("LocalAIService")
struct LocalAIServiceTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private struct MockLocalAIService: LocalAIServiceProviding {
        let mockStatus: AIAvailabilityStatus
        let plan: SetupAdvisorPlan

        func availability() -> AIAvailabilityStatus {
            mockStatus
        }

        func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
            AIPromptBudget.languageInstruction(for: language)
        }

        func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return plan
        }

        func parseInvoice(
            ocrText: String,
            vehicleContext: AIVehicleContext,
            language: AppLanguage
        ) async throws -> ParsedInvoiceData {
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return ParsedInvoiceData(
                category: .ordinary,
                title: language == .it ? "Tagliando" : "Scheduled Service",
                matchedComponentNames: ["Engine Oil & Filter"]
            )
        }

        func parseQuickEntry(
            text: String,
            vehicleContext: AIVehicleContext,
            language: AppLanguage
        ) async throws -> QuickEntryParsedData {
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return QuickEntryParsedData(
                category: .ordinary,
                title: language == .it ? "Cambio Olio" : "Oil Change",
                matchedComponentNames: ["Engine Oil & Filter"]
            )
        }
    }

    private static func makeDate(year: Int, month: Int, day: Int, hour: Int = 0) throws -> Date {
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

    @Test("Bilingual prompt language instructions are distinct and specify English vs Italian output")
    func bilingualPromptLanguageInstructions() {
        let service = LocalAIService.shared
        let enInstruction = service.currentPromptLanguageInstruction(for: .en)
        let itInstruction = service.currentPromptLanguageInstruction(for: .it)

        #expect(!enInstruction.isEmpty)
        #expect(!itInstruction.isEmpty)
        #expect(enInstruction != itInstruction)
        #expect(enInstruction.contains("English"))
        #expect(itInstruction.contains("Italian"))
    }

    @Test("AIPromptBudget preserves short text and truncates oversized OCR input within 4,096-token budget")
    func promptBudgetEstimationAndTruncation() {
        #expect(AIPromptBudget.estimatedTokenCount(for: "") == 0)

        let shortText = "Engine oil 120 EUR\nFront brake pads 85 EUR"
        let shortTruncated = AIPromptBudget.truncate(shortText)
        #expect(shortTruncated == shortText)

        let rawWithExtraWhitespace = "Line 1   \n\n\nLine 2\t\t\n   \nLine 3"
        let normalized = AIPromptBudget.truncate(rawWithExtraWhitespace)
        #expect(normalized == "Line 1\nLine 2\nLine 3")

        let lineUnit = "Fattura Officina Rossi - Sostituzione olio motore e filtro 180.00 EUR\n"
        let oversizedText = String(repeating: lineUnit, count: 250)
        #expect(oversizedText.count > 15_000)

        let truncated = AIPromptBudget.truncate(oversizedText)
        let estimatedInputTokens = AIPromptBudget.estimatedTokenCount(for: truncated)
        let totalContextTokens = estimatedInputTokens + AIPromptBudget.reservedInstructionAndOutputTokens

        #expect(truncated.hasSuffix("..."))
        #expect(estimatedInputTokens <= AIPromptBudget.maxInputEstimatedTokens)
        #expect(totalContextTokens <= AIPromptBudget.maxContextTokens)

        let tightTruncated = AIPromptBudget.truncate(oversizedText, maxTokens: 20)
        let tightTokens = AIPromptBudget.estimatedTokenCount(for: tightTruncated)
        #expect(tightTruncated.hasSuffix("..."))
        #expect(tightTokens <= 20)
    }

    @Test("AIParsingHelpers parses ISO, European, and relative IT/EN dates while rejecting invalid inputs")
    func dateParsingHelpers() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 4, day: 18, hour: 15)
        let expectedSameDay = try Self.makeDate(year: 2026, month: 4, day: 18)
        let expectedPreviousDay = try Self.makeDate(year: 2026, month: 4, day: 17)

        let parsedISO = AIParsingHelpers.parseDate("2026-04-18", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedEU = AIParsingHelpers.parseDate("18/04/2026", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedEUDash = AIParsingHelpers.parseDate("18-04-2026", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedISOTimestamp = AIParsingHelpers.parseDate("2026-04-18T00:00:00Z", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedToday = AIParsingHelpers.parseDate("today", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedOggi = AIParsingHelpers.parseDate("OGGI", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedYesterday = AIParsingHelpers.parseDate("Yesterday", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let parsedIeri = AIParsingHelpers.parseDate("ieri", referenceDate: referenceDate, calendar: Self.utcCalendar)

        #expect(parsedISO == expectedSameDay)
        #expect(parsedEU == expectedSameDay)
        #expect(parsedEUDash == expectedSameDay)
        #expect(parsedISOTimestamp == expectedSameDay)
        #expect(parsedToday == expectedSameDay)
        #expect(parsedOggi == expectedSameDay)
        #expect(parsedYesterday == expectedPreviousDay)
        #expect(parsedIeri == expectedPreviousDay)

        let invalidDates: [String?] = [nil, "", "   ", "not-a-date", "1800-01-01", "2150-05-01", "2026-02-30"]
        for rawDate in invalidDates {
            let parsed = AIParsingHelpers.parseDate(rawDate, referenceDate: referenceDate, calendar: Self.utcCalendar)
            #expect(parsed == nil)
        }
    }

    @Test("AIParsingHelpers parses dotted European dates")
    func dottedDateParsing() throws {
        let referenceDate = try Self.makeDate(year: 2026, month: 12, day: 5)
        let expected = try Self.makeDate(year: 2020, month: 2, day: 1)

        let parsed = AIParsingHelpers.parseDate("01.02.2020", referenceDate: referenceDate, calendar: Self.utcCalendar)
        let impossible = AIParsingHelpers.parseDate("31.02.2020", referenceDate: referenceDate, calendar: Self.utcCalendar)

        #expect(parsed == expected)
        #expect(impossible == nil)
    }

    @Test("AIParsingHelpers resolves parts, labor, total override, and rejects negative or non-finite costs")
    func costSanitizationAndResolution() {
        let matchedSum = AIParsingHelpers.resolveCostFields(partsCost: 120.0, laborCost: 80.0, totalCost: 200.0)
        #expect(matchedSum.parts == 120.0)
        #expect(matchedSum.labor == 80.0)
        #expect(matchedSum.totalOverride == nil)

        let lumpSum = AIParsingHelpers.resolveCostFields(partsCost: nil, laborCost: nil, totalCost: 245.556)
        #expect(lumpSum.parts == nil)
        #expect(lumpSum.labor == nil)
        #expect(lumpSum.totalOverride == 245.56)

        let differingTotal = AIParsingHelpers.resolveCostFields(partsCost: 100.0, laborCost: 50.0, totalCost: 183.0)
        #expect(differingTotal.parts == 100.0)
        #expect(differingTotal.labor == 50.0)
        #expect(differingTotal.totalOverride == 183.0)

        let negativeFiltered = AIParsingHelpers.resolveCostFields(partsCost: -25.0, laborCost: 40.0, totalCost: -10.0)
        #expect(negativeFiltered.parts == nil)
        #expect(negativeFiltered.labor == 40.0)
        #expect(negativeFiltered.totalOverride == nil)

        #expect(AIParsingHelpers.sanitizedCost(-0.01) == nil)
        #expect(AIParsingHelpers.sanitizedCost(.nan) == nil)
        #expect(AIParsingHelpers.sanitizedCost(.infinity) == nil)
        #expect(AIParsingHelpers.sanitizedCost(0.0) == 0.0)
    }

    @Test("AIParsingHelpers maps bilingual enum tokens cleanly")
    func enumTokenParsing() {
        #expect(AIParsingHelpers.parseServiceCategory("ordinary") == .ordinary)
        #expect(AIParsingHelpers.parseServiceCategory("Tagliando") == .ordinary)
        #expect(AIParsingHelpers.parseServiceCategory("unexpectedRepair") == .unexpectedRepair)
        #expect(AIParsingHelpers.parseServiceCategory("Riparazione guasto") == .unexpectedRepair)
        #expect(AIParsingHelpers.parseServiceCategory("warranty") == .warranty)
        #expect(AIParsingHelpers.parseServiceCategory("In garanzia") == .warranty)
        #expect(AIParsingHelpers.parseServiceCategory("unknown-token") == nil)

        #expect(AIParsingHelpers.parsePerformerType("diy") == .diy)
        #expect(AIParsingHelpers.parsePerformerType("Fai da te") == .diy)
        #expect(AIParsingHelpers.parsePerformerType("workshop") == .workshop)
        #expect(AIParsingHelpers.parsePerformerType("Officina") == .workshop)
        #expect(AIParsingHelpers.parsePerformerType("authorizedDealer") == .authorizedDealer)
        #expect(AIParsingHelpers.parsePerformerType("Officina autorizzata") == .authorizedDealer)

        #expect(AIParsingHelpers.parseWarrantyClaimType("legalManufacturer") == .legalManufacturer)
        #expect(AIParsingHelpers.parseWarrantyClaimType("Garanzia legale") == .legalManufacturer)
        #expect(AIParsingHelpers.parseWarrantyClaimType("extended") == .extended)
        #expect(AIParsingHelpers.parseWarrantyClaimType("Estesa") == .extended)
        #expect(AIParsingHelpers.parseWarrantyClaimType("officialRecall") == .officialRecall)
        #expect(AIParsingHelpers.parseWarrantyClaimType("Richiamo ufficiale") == .officialRecall)
    }

    @Test("AIParsingHelpers matches EN and IT component names with deduplication and active preference")
    func bilingualComponentMatching() {
        let inactiveFrontPadsID = UUID()
        let activeFrontPadsID = UUID()
        let serviceID = UUID()
        let brakeFluidID = UUID()
        let chainID = UUID()
        let sparkPlugsID = UUID()

        let components: [AIComponentContext] = [
            AIComponentContext(id: inactiveFrontPadsID, name: "Front Brake Pads", category: .brakePadsFront, isActive: false),
            AIComponentContext(id: activeFrontPadsID, name: "Front Brake Pads", category: .brakePadsFront, isActive: true),
            AIComponentContext(id: serviceID, name: "Scheduled Service", category: .serviceTagliando, isActive: true),
            AIComponentContext(id: brakeFluidID, name: "Brake Fluid", category: .brakeFluid, isActive: true),
            AIComponentContext(id: chainID, name: "Chain & Sprockets", category: .chainDrive, isActive: true),
            AIComponentContext(id: sparkPlugsID, name: "Spark Plugs", category: .sparkPlugs, isActive: true)
        ]

        let enQueries = ["Engine Oil & Filter", "Front Brake Pads", "Chain & Sprockets"]
        let enMatches = AIParsingHelpers.matchComponentIDs(from: enQueries, in: components)
        let expectedEnMatches: [UUID] = [serviceID, activeFrontPadsID, chainID]
        #expect(enMatches == expectedEnMatches)

        let itQueries = ["tagliando olio", "pastiglie anteriori", "Front Brake Pads", "liquido freni", "catena", "candele"]
        let itMatches = AIParsingHelpers.matchComponentIDs(from: itQueries, in: components)
        let expectedItMatches: [UUID] = [serviceID, activeFrontPadsID, brakeFluidID, chainID, sparkPlugsID]
        #expect(itMatches == expectedItMatches)

        let fallbackMatches = AIParsingHelpers.matchComponentIDs(
            from: [],
            searchFallbackText: "Sostituito liquido freni DOT 4 e candele",
            in: components
        )
        let expectedFallbackMatches: [UUID] = [brakeFluidID, sparkPlugsID]
        #expect(fallbackMatches == expectedFallbackMatches)
    }

    @Test("AIUnavailabilityReason, AIAvailabilityStatus, and AIServiceError expose non-empty unique localization keys")
    func errorAndAvailabilityLocalizationKeys() {
        let reasons: [AIUnavailabilityReason] = AIUnavailabilityReason.allCases
        let reasonKeys = reasons.map { $0.localizationKey }
        for key in reasonKeys {
            #expect(!key.isEmpty)
        }
        let uniqueReasonKeys = Set(reasonKeys)
        #expect(uniqueReasonKeys.count == reasonKeys.count)

        let statuses: [AIAvailabilityStatus] = [
            .available,
            .unavailable(.deviceNotEligible),
            .unavailable(.appleIntelligenceNotEnabled),
            .unavailable(.modelNotReady),
            .unavailable(.frameworkUnavailable),
            .unavailable(.unknown)
        ]
        let statusKeys = statuses.map { $0.localizationKey }
        for key in statusKeys {
            #expect(!key.isEmpty)
        }
        let uniqueStatusKeys = Set(statusKeys)
        #expect(uniqueStatusKeys.count == statusKeys.count)
        #expect(AIAvailabilityStatus.available.isAvailable == true)
        #expect(AIAvailabilityStatus.available.unavailabilityReason == nil)
        #expect(AIAvailabilityStatus.unavailable(.modelNotReady).isAvailable == false)
        #expect(AIAvailabilityStatus.unavailable(.modelNotReady).unavailabilityReason == .modelNotReady)

        let errors: [AIServiceError] = [
            .unavailable(.deviceNotEligible),
            .emptyInput,
            .contextWindowExceeded,
            .guardrailViolation,
            .refused,
            .unsupportedLocale,
            .decodingFailed,
            .generationFailed("failure"),
            .timedOut
        ]
        let errorKeys = errors.map { $0.localizationKey }
        for key in errorKeys {
            #expect(!key.isEmpty)
            #expect(key.hasPrefix("ai.error."))
        }
        let uniqueErrorKeys = Set(errorKeys)
        #expect(uniqueErrorKeys.count == errorKeys.count)
        #expect(AIServiceError.unavailable(.modelNotReady).unavailabilityReason == .modelNotReady)
        #expect(AIServiceError.emptyInput.unavailabilityReason == nil)
        #expect(AIServiceError.timedOut.localizationKey == "ai.error.timed_out")
    }

    @MainActor
    @Test("AIVehicleContext extracts pure Sendable snapshot from SwiftData Vehicle")
    func vehicleContextExtraction() throws {
        let container = try Self.makeInMemoryContainer()
        let context = container.mainContext

        let vehicle = Vehicle(
            name: "Aprilia RS 660",
            type: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            brand: "Aprilia",
            model: "RS 660",
            year: 2024,
            usageUnit: .kilometers,
            currentCounter: 8_450
        )
        context.insert(vehicle)

        let component = MaintenanceComponent(
            vehicle: vehicle,
            name: "Scheduled Service",
            category: .serviceTagliando,
            isActive: true
        )
        context.insert(component)
        vehicle.components = [component]
        try context.save()

        let snapshot = AIVehicleContext(vehicle: vehicle)
        #expect(snapshot.id == vehicle.id)
        #expect(snapshot.name == "Aprilia RS 660")
        #expect(snapshot.vehicleType == .motorcycle)
        #expect(snapshot.trackUsageMode == .mixedRoadAndTrack)
        #expect(snapshot.usageUnit == .kilometers)
        #expect(snapshot.brand == "Aprilia")
        #expect(snapshot.model == "RS 660")
        #expect(snapshot.year == 2024)
        #expect(snapshot.currentCounter == 8_450)
        #expect(snapshot.components.count == 1)
        #expect(snapshot.components.first?.id == component.id)
        #expect(snapshot.components.first?.category == .serviceTagliando)
    }

    @Test("LocalAIService simulator availability handles unavailable state gracefully across all endpoints")
    func simulatorAvailabilityFallback() async throws {
        let service = LocalAIService.shared
        let status = service.availability()
        #expect(!status.localizationKey.isEmpty)

        let request = SetupAdvisorRequest(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            brand: "Ducati",
            model: "Panigale V4",
            year: 2025,
            currentCounter: 4_200,
            language: .en
        )
        let vehicleContext = AIVehicleContext(
            name: "Panigale V4",
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            brand: "Ducati",
            model: "Panigale V4",
            year: 2025,
            currentCounter: 4_200,
            components: []
        )

        if case .unavailable(let expectedReason) = status {
            #expect(status.isAvailable == false)
            #expect(status.unavailabilityReason == expectedReason)

            await #expect(throws: AIServiceError.unavailable(expectedReason)) {
                _ = try await service.suggestMaintenancePlan(request)
            }
            await #expect(throws: AIServiceError.unavailable(expectedReason)) {
                _ = try await service.parseInvoice(
                    ocrText: "Tagliando olio motore 240 EUR",
                    vehicleContext: vehicleContext,
                    language: .it
                )
            }
            await #expect(throws: AIServiceError.unavailable(expectedReason)) {
                _ = try await service.parseQuickEntry(
                    text: "Cambiato olio motore e pastiglie anteriori oggi a 4200 km",
                    vehicleContext: vehicleContext,
                    language: .it
                )
            }
        } else {
            #expect(status.isAvailable == true)
            #expect(status.unavailabilityReason == nil)
        }

        let mockPlan = SetupAdvisorPlan(serviceIntervalUsage: 10_000, serviceIntervalMonths: 12, keyChecks: ["Check chain tension"])
        let mockProvider: any LocalAIServiceProviding = MockLocalAIService(mockStatus: .available, plan: mockPlan)
        let suggested = try await mockProvider.suggestMaintenancePlan(request)
        #expect(suggested == mockPlan)
    }

    @Test("Feature response caps leave room for a complete answer and stay inside the output reserve")
    func featureResponseCapsAreGenerous() {
        let caps = AIPromptBudget.featureMaxResponseTokens
        #expect(caps.count == 6)
        for cap in caps {
            #expect(cap > AIPromptBudget.documentMaxResponseTokens)
            #expect(cap < AIPromptBudget.reservedInstructionAndOutputTokens)
        }
        #expect(AIPromptBudget.invoiceMaxResponseTokens >= 2 * 450)
        #expect(AIPromptBudget.quickEntryMaxResponseTokens >= 2 * 450)
    }
}
