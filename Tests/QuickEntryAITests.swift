import Foundation
import Testing
@testable import Overstint

@Suite("QuickEntryAI", .serialized)
struct QuickEntryAITests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private actor CallRecorder {
        private(set) var calls: [(text: String, language: AppLanguage)] = []

        func record(text: String, language: AppLanguage) {
            calls.append((text, language))
        }

        func count() -> Int {
            calls.count
        }

        func last() -> (text: String, language: AppLanguage)? {
            calls.last
        }
    }

    private struct MockQuickEntryAIService: LocalAIServiceProviding {
        let mockStatus: AIAvailabilityStatus
        let quickEntryResult: Result<QuickEntryParsedData, AIServiceError>
        let recorder: CallRecorder?

        init(
            mockStatus: AIAvailabilityStatus = .available,
            quickEntryResult: Result<QuickEntryParsedData, AIServiceError>,
            recorder: CallRecorder? = nil
        ) {
            self.mockStatus = mockStatus
            self.quickEntryResult = quickEntryResult
            self.recorder = recorder
        }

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
            return SetupAdvisorPlan()
        }

        func parseInvoice(
            ocrText: String,
            vehicleContext: AIVehicleContext,
            language: AppLanguage
        ) async throws -> ParsedInvoiceData {
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return ParsedInvoiceData()
        }

        func parseQuickEntry(
            text: String,
            vehicleContext: AIVehicleContext,
            language: AppLanguage
        ) async throws -> QuickEntryParsedData {
            if let recorder {
                await recorder.record(text: text, language: language)
            }
            if case .unavailable(let reason) = mockStatus {
                throw AIServiceError.unavailable(reason)
            }
            return try quickEntryResult.get()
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

    private static func makeSampleVehicleContext(
        oilServiceID: UUID = UUID(),
        frontPadsID: UUID = UUID(),
        rearPadsID: UUID = UUID(),
        chainDriveID: UUID = UUID()
    ) -> AIVehicleContext {
        let components = [
            AIComponentContext(id: oilServiceID, name: "Oil Service", category: .serviceTagliando),
            AIComponentContext(id: frontPadsID, name: "Front Brake Pads", category: .brakePadsFront),
            AIComponentContext(id: rearPadsID, name: "Rear Brake Pads", category: .brakePadsRear),
            AIComponentContext(id: chainDriveID, name: "Chain & Sprockets", category: .chainDrive)
        ]

        return AIVehicleContext(
            name: "Ducati Monster",
            vehicleType: .motorcycle,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            brand: "Ducati",
            model: "Monster",
            year: 2024,
            currentCounter: 18_000,
            components: components
        )
    }

    @Test("Italian ordinary service note resolves yesterday date, costs, performer, and matched components")
    func italianOrdinaryServiceNote() async throws {
        let oilServiceID = UUID()
        let frontPadsID = UUID()
        let vehicleContext = Self.makeSampleVehicleContext(
            oilServiceID: oilServiceID,
            frontPadsID: frontPadsID
        )
        let referenceDate = try Self.makeDate(year: 2026, month: 5, day: 10, hour: 16)
        let expectedYesterday = try Self.makeDate(year: 2026, month: 5, day: 9)

        let input = "Ieri ho cambiato olio motore e pastiglie anteriori da Moto Garage a 18.400 km, spesi 210 euro di ricambi e 90 di manodopera"
        let parsed = QuickEntryParsedData(
            category: .ordinary,
            title: "Cambio olio e pastiglie anteriori",
            isoDate: "ieri",
            counterAtService: 18_400,
            performedBy: .workshop,
            workshopName: "  Moto Garage  ",
            partsCost: 210,
            laborCost: 90,
            totalCost: 300,
            matchedComponentNames: ["olio motore", "pastiglie anteriori"],
            notes: nil
        )
        let recorder = CallRecorder()
        let mockService = MockQuickEntryAIService(
            mockStatus: .available,
            quickEntryResult: .success(parsed),
            recorder: recorder
        )
        let quickEntryAI = QuickEntryAI(aiService: mockService)

        #expect(quickEntryAI.availability() == .available)

        let prefill = try await quickEntryAI.parse(
            text: "  \(input)  ",
            vehicleContext: vehicleContext,
            language: .it,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        let recordedCall = try #require(await recorder.last())
        #expect(recordedCall.text == input)
        #expect(recordedCall.language == .it)

        #expect(prefill.category == .ordinary)
        #expect(prefill.title == "Cambio olio e pastiglie anteriori")
        #expect(prefill.date == expectedYesterday)
        #expect(prefill.counterAtService == 18_400)
        #expect(prefill.performedBy == .workshop)
        #expect(prefill.workshopName == "Moto Garage")
        #expect(prefill.partsCost == 210)
        #expect(prefill.laborCost == 90)
        #expect(prefill.totalCostOverride == nil)
        let expectedMatchedIDs = [oilServiceID, frontPadsID]
        #expect(prefill.matchedComponentIDs == expectedMatchedIDs)
        #expect(prefill.downtimeDays == nil)
        #expect(prefill.warrantyType == nil)
        #expect(prefill.claimNumber == nil)
        #expect(prefill.coveredValueEstimate == nil)
        #expect(prefill.notes == input)
        #expect(prefill.attachmentPaths.isEmpty)
    }

    @Test("Italian general maintenance note matches components")
    func italianGeneralMaintenanceNote() async throws {
        let oilServiceID = UUID()
        let frontPadsID = UUID()
        let vehicleContext = Self.makeSampleVehicleContext(
            oilServiceID: oilServiceID,
            frontPadsID: frontPadsID
        )
        let referenceDate = try Self.makeDate(year: 2026, month: 5, day: 10, hour: 16)

        let input = "Ieri ho cambiato olio motore e pastiglie anteriori a 18.400 km"
        let parsed = QuickEntryParsedData(
            category: .generalMaintenance,
            title: "Cambio gomme",
            isoDate: "ieri",
            counterAtService: 18_400,
            performedBy: .workshop,
            workshopName: nil,
            partsCost: nil,
            laborCost: nil,
            totalCost: nil,
            matchedComponentNames: ["olio motore", "pastiglie anteriori"],
            notes: nil
        )
        let recorder = CallRecorder()
        let mockService = MockQuickEntryAIService(
            mockStatus: .available,
            quickEntryResult: .success(parsed),
            recorder: recorder
        )
        let quickEntryAI = QuickEntryAI(aiService: mockService)

        let prefill = try await quickEntryAI.parse(
            text: input,
            vehicleContext: vehicleContext,
            language: .it,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(prefill.category == .generalMaintenance)
        let expectedMatchedIDs = [oilServiceID, frontPadsID]
        #expect(prefill.matchedComponentIDs == expectedMatchedIDs)
    }

    @Test("English unexpected repair note populates downtime, symptom, total override, and skips component matching")
    func englishUnexpectedRepairNote() async throws {
        let vehicleContext = Self.makeSampleVehicleContext()
        let referenceDate = try Self.makeDate(year: 2026, month: 5, day: 10, hour: 11)
        let expectedToday = try Self.makeDate(year: 2026, month: 5, day: 10)

        let input = "Alternator failed today at 42,000 km, car in shop 4 days, total bill 650"
        let parsed = QuickEntryParsedData(
            category: .unexpectedRepair,
            title: "Alternator Replacement",
            isoDate: "today",
            counterAtService: 42_000,
            performedBy: .workshop,
            workshopName: "Apex Garage",
            partsCost: nil,
            laborCost: nil,
            totalCost: 650,
            matchedComponentNames: ["Oil Service"],
            symptomDescription: "Alternator stopped charging battery",
            downtimeDays: 4,
            warrantyType: .legalManufacturer,
            claimNumber: "IGNORED",
            coveredValueEstimate: 250,
            notes: "Alternator failed today; replaced unit"
        )
        let quickEntryAI = QuickEntryAI(
            aiService: MockQuickEntryAIService(quickEntryResult: .success(parsed))
        )

        let prefill = try await quickEntryAI.parse(
            text: input,
            vehicleContext: vehicleContext,
            language: .en,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(prefill.category == .unexpectedRepair)
        #expect(prefill.title == "Alternator Replacement")
        #expect(prefill.date == expectedToday)
        #expect(prefill.counterAtService == 42_000)
        #expect(prefill.downtimeDays == 4)
        #expect(prefill.totalCostOverride == 650)
        #expect(prefill.partsCost == nil)
        #expect(prefill.laborCost == nil)
        #expect(prefill.matchedComponentIDs.isEmpty)
        #expect(prefill.symptomDescription == "Alternator stopped charging battery")
        #expect(prefill.warrantyType == nil)
        #expect(prefill.claimNumber == nil)
        #expect(prefill.coveredValueEstimate == nil)
        #expect(prefill.notes == "Alternator failed today; replaced unit")
    }

    @Test("Italian warranty claim note preserves recall, claim code, covered value, and authorized dealer")
    func italianWarrantyClaimNote() async throws {
        let vehicleContext = Self.makeSampleVehicleContext()
        let referenceDate = try Self.makeDate(year: 2026, month: 5, day: 10)
        let expectedDate = try Self.makeDate(year: 2026, month: 5, day: 8)

        let input = "Richiamo ufficiale pompa carburante in concessionaria, codice CLM-882, valore coperto 540 euro"
        let parsed = QuickEntryParsedData(
            category: .warranty,
            title: "Richiamo pompa carburante",
            isoDate: "2026-05-08",
            counterAtService: 19_200,
            performedBy: .authorizedDealer,
            workshopName: "Ducati Milano",
            partsCost: 0,
            laborCost: 0,
            totalCost: nil,
            matchedComponentNames: ["Oil Service"],
            symptomDescription: nil,
            downtimeDays: 2,
            warrantyType: .officialRecall,
            claimNumber: " CLM-882 ",
            coveredValueEstimate: 540,
            notes: nil
        )
        let quickEntryAI = QuickEntryAI(
            aiService: MockQuickEntryAIService(quickEntryResult: .success(parsed))
        )

        let prefill = try await quickEntryAI.parse(
            text: input,
            vehicleContext: vehicleContext,
            language: .it,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )

        #expect(prefill.category == .warranty)
        #expect(prefill.date == expectedDate)
        #expect(prefill.warrantyType == .officialRecall)
        #expect(prefill.claimNumber == "CLM-882")
        #expect(prefill.coveredValueEstimate == 540)
        #expect(prefill.performedBy == .authorizedDealer)
        #expect(prefill.workshopName == "Ducati Milano")
        #expect(prefill.matchedComponentIDs.isEmpty)
        #expect(prefill.downtimeDays == nil)
        #expect(prefill.notes == input)
    }

    @Test("Post-processing covers all WarrantyClaimType and ServiceCategory paths plus numeric clamping")
    func postProcessingClampingFallbackAndWarrantyTypes() throws {
        let oilServiceID = UUID()
        let chainDriveID = UUID()
        let vehicleContext = Self.makeSampleVehicleContext(
            oilServiceID: oilServiceID,
            chainDriveID: chainDriveID
        )
        let referenceDate = try Self.makeDate(year: 2026, month: 6, day: 1)

        // Legal manufacturer warranty with negative coveredValueEstimate stripped
        let legalParsed = QuickEntryParsedData(
            category: .warranty,
            warrantyType: .legalManufacturer,
            claimNumber: "LM-101",
            coveredValueEstimate: -50
        )
        let legalPrefill = QuickEntryAI.makePrefill(
            from: legalParsed,
            originalText: "Legal warranty alternator swap",
            vehicleContext: vehicleContext,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(legalPrefill.category == .warranty)
        #expect(legalPrefill.warrantyType == .legalManufacturer)
        #expect(legalPrefill.claimNumber == "LM-101")
        #expect(legalPrefill.coveredValueEstimate == nil)

        // Extended warranty with valid covered value
        let extendedParsed = QuickEntryParsedData(
            category: .warranty,
            warrantyType: .extended,
            claimNumber: "   ",
            coveredValueEstimate: 320.456
        )
        let extendedPrefill = QuickEntryAI.makePrefill(
            from: extendedParsed,
            originalText: "Extended warranty gearbox sensor",
            vehicleContext: vehicleContext,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(extendedPrefill.warrantyType == .extended)
        #expect(extendedPrefill.claimNumber == nil)
        #expect(extendedPrefill.coveredValueEstimate == 320.46)

        // Unexpected repair clamps downtimeDays to 0...365 and sanitizes invalid counters
        let upperClampedRepair = QuickEntryAI.makePrefill(
            from: QuickEntryParsedData(
                category: .unexpectedRepair,
                counterAtService: -120,
                downtimeDays: 999
            ),
            originalText: "Long repair",
            vehicleContext: vehicleContext,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(upperClampedRepair.downtimeDays == 365)
        #expect(upperClampedRepair.counterAtService == nil)

        let lowerClampedRepair = QuickEntryAI.makePrefill(
            from: QuickEntryParsedData(
                category: .unexpectedRepair,
                counterAtService: .infinity,
                downtimeDays: -4
            ),
            originalText: "Quick roadside fix",
            vehicleContext: vehicleContext,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(lowerClampedRepair.downtimeDays == 0)
        #expect(lowerClampedRepair.counterAtService == nil)

        // Nil category still performs deterministic fallback component matching from original text
        let nilCategoryPrefill = QuickEntryAI.makePrefill(
            from: QuickEntryParsedData(
                category: nil,
                counterAtService: 18_650.5,
                performedBy: .diy,
                partsCost: 60,
                laborCost: 0,
                totalCost: 85,
                matchedComponentNames: []
            ),
            originalText: "DIY engine oil and chain drive replacement",
            vehicleContext: vehicleContext,
            referenceDate: referenceDate,
            calendar: Self.utcCalendar
        )
        #expect(nilCategoryPrefill.category == nil)
        #expect(nilCategoryPrefill.performedBy == .diy)
        #expect(nilCategoryPrefill.counterAtService == 18_650.5)
        #expect(nilCategoryPrefill.totalCostOverride == 85)
        let expectedFallbackIDs = [chainDriveID, oilServiceID]
        #expect(nilCategoryPrefill.matchedComponentIDs == expectedFallbackIDs)
    }

    @Test("Validation rejects empty input, guards unavailability, and propagates AIServiceError cases")
    func validationAvailabilityAndErrorFallbacks() async {
        let vehicleContext = Self.makeSampleVehicleContext()
        let recorder = CallRecorder()

        let availableService = MockQuickEntryAIService(
            mockStatus: .available,
            quickEntryResult: .success(QuickEntryParsedData(category: .ordinary)),
            recorder: recorder
        )
        let availableQuickEntry = QuickEntryAI(aiService: availableService)

        await #expect(throws: AIServiceError.emptyInput) {
            _ = try await availableQuickEntry.parse(
                text: "   \n  ",
                vehicleContext: vehicleContext,
                language: .en
            )
        }
        let emptyCallCount = await recorder.count()
        #expect(emptyCallCount == 0)

        let unavailableService = MockQuickEntryAIService(
            mockStatus: .unavailable(.modelNotReady),
            quickEntryResult: .success(QuickEntryParsedData(category: .ordinary)),
            recorder: recorder
        )
        let unavailableQuickEntry = QuickEntryAI(aiService: unavailableService)
        #expect(unavailableQuickEntry.availability() == .unavailable(.modelNotReady))

        await #expect(throws: AIServiceError.unavailable(.modelNotReady)) {
            _ = try await unavailableQuickEntry.parse(
                text: "Changed oil at 15000 km",
                vehicleContext: vehicleContext,
                language: .en
            )
        }
        let unavailableCallCount = await recorder.count()
        #expect(unavailableCallCount == 0)

        let defaultQuickEntry = QuickEntryAI()
        #expect(defaultQuickEntry.availability() == LocalAIService.shared.availability())

        let propagatedErrors: [AIServiceError] = [
            .refused,
            .contextWindowExceeded,
            .guardrailViolation,
            .unsupportedLocale,
            .decodingFailed,
            .generationFailed("session failed")
        ]

        for expectedError in propagatedErrors {
            let failingAI = QuickEntryAI(
                aiService: MockQuickEntryAIService(
                    mockStatus: .available,
                    quickEntryResult: .failure(expectedError)
                )
            )

            await #expect(throws: expectedError) {
                _ = try await failingAI.parse(
                    text: "Tagliando 20000 km",
                    vehicleContext: vehicleContext,
                    language: .it
                )
            }
        }
    }

    @Test("A model that never answers throws timedOut in time; the busy Quick Entry gate throws at once")
    func stuckModelTimesOut() async throws {
        let vehicleContext = Self.makeSampleVehicleContext()
        let gate = OnDeviceAIGate()
        let quickEntry = QuickEntryAI(aiService: StuckLocalAIService(), aiTimeout: .milliseconds(200), aiGate: gate)
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: AIServiceError.timedOut) {
            _ = try await quickEntry.parse(
                text: "Tagliando TEST 120 euro",
                vehicleContext: vehicleContext,
                language: .it
            )
        }
        #expect(start.duration(to: clock.now) < .seconds(5))

        let busyStart = clock.now
        let patient = QuickEntryAI(aiService: StuckLocalAIService(), aiTimeout: .seconds(30), aiGate: gate)
        await #expect(throws: AIServiceError.timedOut) {
            _ = try await patient.parse(
                text: "Tagliando TEST 120 euro",
                vehicleContext: vehicleContext,
                language: .it
            )
        }
        #expect(busyStart.duration(to: clock.now) < .seconds(1))

        let freshGate = OnDeviceAIGate()
        let emptyInput = QuickEntryAI(aiService: StuckLocalAIService(), aiTimeout: .milliseconds(200), aiGate: freshGate)
        await #expect(throws: AIServiceError.emptyInput) {
            _ = try await emptyInput.parse(text: "   ", vehicleContext: vehicleContext, language: .it)
        }
        #expect(!freshGate.isBusy)
    }
}
