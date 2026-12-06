import Foundation
import Testing
@testable import Overstint

@Suite("SetupAdvisorAI", .serialized)
struct SetupAdvisorAITests {
    private actor SetupAdvisorCallRecorder {
        private var requests: [SetupAdvisorRequest] = []

        func record(_ request: SetupAdvisorRequest) {
            requests.append(request)
        }

        func recordedRequests() -> [SetupAdvisorRequest] {
            requests
        }
    }

    private struct MockSetupLocalAIService: LocalAIServiceProviding {
        let mockAvailability: AIAvailabilityStatus
        let result: Result<SetupAdvisorPlan, AIServiceError>
        let recorder: SetupAdvisorCallRecorder?

        init(
            availability: AIAvailabilityStatus = .available,
            result: Result<SetupAdvisorPlan, AIServiceError>,
            recorder: SetupAdvisorCallRecorder? = nil
        ) {
            self.mockAvailability = availability
            self.result = result
            self.recorder = recorder
        }

        func availability() -> AIAvailabilityStatus {
            mockAvailability
        }

        func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
            AIPromptBudget.languageInstruction(for: language)
        }

        func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
            await recorder?.record(request)
            switch mockAvailability {
            case .available:
                return try result.get()
            case .unavailable(let reason):
                throw AIServiceError.unavailable(reason)
            }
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
    }

    private static func makeDrafts(
        vehicleType: VehicleType,
        trackUsageMode: TrackUsageMode,
        usageUnit: UsageUnit,
        language: AppLanguage
    ) -> [WizardComponentDraft] {
        PresetFactory.makePresets(
            vehicleType: vehicleType,
            trackUsageMode: trackUsageMode,
            usageUnit: usageUnit,
            language: language
        )
        .components
        .map(WizardComponentDraft.init(preset:))
    }

    private static func draft(
        for category: ComponentCategory,
        in drafts: [WizardComponentDraft]
    ) -> WizardComponentDraft? {
        drafts.first { $0.category == category }
    }

    @Test("Italian motorcycle mixedRoadAndTrack happy path updates mapped components and trims 3 keyChecks")
    func italianMotorcycleMixedHappyPath() async throws {
        let initialDrafts = Self.makeDrafts(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            language: .it
        )

        let plan = SetupAdvisorPlan(
            serviceIntervalUsage: 6_000,
            serviceIntervalMonths: 12,
            brakePadsFrontUsage: 10_000,
            brakePadsRearUsage: 18_000,
            tiresUsage: 5_000,
            tiresMonths: 36,
            serviceTrackMultiplier: 4.5,
            brakePadsTrackMultiplier: 5.0,
            tiresTrackMultiplier: 6.5,
            keyChecks: [
                "  Controllo gioco catena  ",
                "   ",
                "Spessore pastiglie anteriori",
                "Controllo gioco catena",
                "Pressione pneumatici a freddo",
                "Controllo extra oltre il limite"
            ],
            rationale: "  Intervalli tarati per Ducati Panigale V4 con uso strada e pista.  "
        )

        let recorder = SetupAdvisorCallRecorder()
        let mockService = MockSetupLocalAIService(result: .success(plan), recorder: recorder)
        let advisor = SetupAdvisorAI(aiService: mockService)

        let request = SetupAdvisorRequest(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            brand: "Ducati",
            model: "Panigale V4",
            year: 2025,
            currentCounter: 3_400,
            language: .it
        )

        let result = try await advisor.advise(request: request, currentDrafts: initialDrafts)
        let recorded = await recorder.recordedRequests()

        #expect(recorded.count == 1)
        #expect(recorded.first?.language == .it)
        #expect(recorded.first == request)

        let expectedChecks = [
            "Controllo gioco catena",
            "Spessore pastiglie anteriori",
            "Pressione pneumatici a freddo"
        ]
        #expect(result.keyChecks == expectedChecks)
        #expect(result.rationale == "Intervalli tarati per Ducati Panigale V4 con uso strada e pista.")

        let serviceDraft = try #require(Self.draft(for: .serviceTagliando, in: result.updatedDrafts))
        #expect(serviceDraft.usageInterval == 6_000)
        #expect(serviceDraft.timeIntervalMonths == 12)
        #expect(serviceDraft.trackWearMultiplier == 4.5)

        let frontPads = try #require(Self.draft(for: .brakePadsFront, in: result.updatedDrafts))
        #expect(frontPads.usageInterval == 10_000)
        #expect(frontPads.timeIntervalMonths == nil)
        #expect(frontPads.trackWearMultiplier == 5.0)

        let rearPads = try #require(Self.draft(for: .brakePadsRear, in: result.updatedDrafts))
        #expect(rearPads.usageInterval == 18_000)
        #expect(rearPads.timeIntervalMonths == nil)
        #expect(rearPads.trackWearMultiplier == 5.0)

        let frontTires = try #require(Self.draft(for: .tiresFront, in: result.updatedDrafts))
        #expect(frontTires.usageInterval == 5_000)
        #expect(frontTires.timeIntervalMonths == 36)
        #expect(frontTires.trackWearMultiplier == 6.5)

        let rearTires = try #require(Self.draft(for: .tiresRear, in: result.updatedDrafts))
        #expect(rearTires.usageInterval == 5_000)
        #expect(rearTires.timeIntervalMonths == 36)
        #expect(rearTires.trackWearMultiplier == 6.5)

        // Unmapped motorcycle component must keep its preset configuration intact.
        let initialChain = try #require(Self.draft(for: .chainDrive, in: initialDrafts))
        let updatedChain = try #require(Self.draft(for: .chainDrive, in: result.updatedDrafts))
        #expect(updatedChain == initialChain)
        #expect(!result.updatedComponentIDs.contains(updatedChain.id))
        #expect(result.updatedComponentIDs.contains(serviceDraft.id))
        #expect(result.updatedComponentIDs.contains(frontPads.id))
        #expect(result.updatedComponentIDs.contains(rearPads.id))
        #expect(result.updatedComponentIDs.contains(frontTires.id))
        #expect(result.updatedComponentIDs.contains(rearTires.id))
    }

    @Test("English car in miles preserves language, updates summer set, leaves paused winter set intact, and forces roadOnly multiplier to 1.0")
    func englishCarMilesHappyPathAndWinterProtection() async throws {
        let initialDrafts = Self.makeDrafts(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .miles,
            language: .en
        )

        let plan = SetupAdvisorPlan(
            serviceIntervalUsage: 7_500,
            serviceIntervalMonths: 12,
            brakePadsFrontUsage: 22_000,
            brakePadsRearUsage: 30_000,
            tiresUsage: 28_000,
            tiresMonths: 48,
            serviceTrackMultiplier: 3.5,
            brakePadsTrackMultiplier: 4.0,
            tiresTrackMultiplier: 5.0,
            keyChecks: [
                "Inspect front brake rotor lip",
                "Check summer tire inner shoulder wear"
            ],
            rationale: "Shortened oil intervals suited for spirited road driving."
        )

        let recorder = SetupAdvisorCallRecorder()
        let mockService = MockSetupLocalAIService(result: .success(plan), recorder: recorder)
        let advisor = SetupAdvisorAI(aiService: mockService)

        let request = SetupAdvisorRequest(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .miles,
            brand: "Porsche",
            model: "911 Carrera",
            year: 2024,
            currentCounter: 11_200,
            language: .en
        )

        let result = try await advisor.advise(request: request, currentDrafts: initialDrafts)
        let recorded = await recorder.recordedRequests()

        #expect(recorded.count == 1)
        #expect(recorded.first?.language == .en)
        #expect(recorded.first?.usageUnit == .miles)

        let expectedChecks = [
            "Inspect front brake rotor lip",
            "Check summer tire inner shoulder wear"
        ]
        #expect(result.keyChecks == expectedChecks)

        let serviceDraft = try #require(Self.draft(for: .serviceTagliando, in: result.updatedDrafts))
        #expect(serviceDraft.usageInterval == 7_500)
        #expect(serviceDraft.timeIntervalMonths == 12)
        #expect(serviceDraft.trackWearMultiplier == 1.0)

        let summerTires = try #require(Self.draft(for: .tireSetSummer, in: result.updatedDrafts))
        #expect(summerTires.usageInterval == 28_000)
        #expect(summerTires.timeIntervalMonths == 48)
        #expect(summerTires.trackWearMultiplier == 1.0)
        #expect(summerTires.isPaused == false)

        // Seasonal paused winter set must keep its paused state and original preset intervals.
        let initialWinter = try #require(Self.draft(for: .tireSetWinter, in: initialDrafts))
        let updatedWinter = try #require(Self.draft(for: .tireSetWinter, in: result.updatedDrafts))
        #expect(updatedWinter.isPaused == true)
        #expect(updatedWinter == initialWinter)

        let allMultipliersAreOne = result.updatedDrafts.allSatisfy { $0.trackWearMultiplier == 1.0 }
        #expect(allMultipliersAreOne)
    }

    @Test("Clamping rejects negative/NaN intervals, bounds km/months/multipliers, and forces non-mixed multipliers to 1.0")
    func clampingSaneBoundsKilometersAndModes() async throws {
        let initialDrafts = Self.makeDrafts(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            language: .it
        )

        let initialService = try #require(Self.draft(for: .serviceTagliando, in: initialDrafts))
        let initialFrontTires = try #require(Self.draft(for: .tiresFront, in: initialDrafts))
        let initialRearTires = try #require(Self.draft(for: .tiresRear, in: initialDrafts))

        let extremePlan = SetupAdvisorPlan(
            serviceIntervalUsage: -500,
            serviceIntervalMonths: -6,
            brakePadsFrontUsage: 999_999,
            brakePadsRearUsage: 50,
            tiresUsage: .nan,
            tiresMonths: 500,
            serviceTrackMultiplier: 25.0,
            brakePadsTrackMultiplier: 0.2,
            tiresTrackMultiplier: 4.3,
            keyChecks: ["Controllo serraggio pinze"]
        )

        let mockService = MockSetupLocalAIService(result: .success(extremePlan))
        let advisor = SetupAdvisorAI(aiService: mockService)

        let request = SetupAdvisorRequest(
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            brand: "Yamaha",
            model: "R1",
            year: 2024,
            language: .it
        )

        let result = try await advisor.advise(request: request, currentDrafts: initialDrafts)

        let updatedService = try #require(Self.draft(for: .serviceTagliando, in: result.updatedDrafts))
        #expect(updatedService.usageInterval == initialService.usageInterval)
        #expect(updatedService.timeIntervalMonths == initialService.timeIntervalMonths)
        #expect(updatedService.trackWearMultiplier == 8.0)

        let updatedFrontPads = try #require(Self.draft(for: .brakePadsFront, in: result.updatedDrafts))
        #expect(updatedFrontPads.usageInterval == 100_000)
        #expect(updatedFrontPads.trackWearMultiplier == 1.0)

        let updatedRearPads = try #require(Self.draft(for: .brakePadsRear, in: result.updatedDrafts))
        #expect(updatedRearPads.usageInterval == 250)
        #expect(updatedRearPads.trackWearMultiplier == 1.0)

        let updatedFrontTires = try #require(Self.draft(for: .tiresFront, in: result.updatedDrafts))
        #expect(updatedFrontTires.usageInterval == initialFrontTires.usageInterval)
        #expect(updatedFrontTires.timeIntervalMonths == 120)
        #expect(updatedFrontTires.trackWearMultiplier == 4.5)

        let updatedRearTires = try #require(Self.draft(for: .tiresRear, in: result.updatedDrafts))
        #expect(updatedRearTires.usageInterval == initialRearTires.usageInterval)
        #expect(updatedRearTires.timeIntervalMonths == 120)
        #expect(updatedRearTires.trackWearMultiplier == 4.5)

        // Verify .roadOnly and .trackOnly both force multipliers to 1.0 even when high multipliers are suggested.
        for nonMixedMode in [TrackUsageMode.roadOnly, TrackUsageMode.trackOnly] {
            let modeDrafts = Self.makeDrafts(
                vehicleType: .motorcycle,
                trackUsageMode: nonMixedMode,
                usageUnit: .kilometers,
                language: .en
            )
            let mapped = SetupAdvisorAI.applyPlan(
                extremePlan,
                to: modeDrafts,
                trackUsageMode: nonMixedMode,
                usageUnit: .kilometers
            )
            let allOne = mapped.drafts.allSatisfy { $0.trackWearMultiplier == 1.0 }
            #expect(allOne)
        }
    }

    @Test("Unit bounds clamp miles, hours, and cycles while preserving triggerMode semantics")
    func unitBoundsAndTriggerModeSemantics() throws {
        let unitCases: [(UsageUnit, Double, Double)] = [
            (.miles, 150, 65_000),
            (.hours, 5, 1_000),
            (.cycles, 5, 500)
        ]

        let extremeLowHighPlan = SetupAdvisorPlan(
            serviceIntervalUsage: 1,
            serviceIntervalMonths: 0,
            brakePadsFrontUsage: 200_000,
            brakePadsRearUsage: .infinity,
            tiresUsage: 2,
            tiresMonths: 24,
            serviceTrackMultiplier: 2.24,
            brakePadsTrackMultiplier: -3.0,
            tiresTrackMultiplier: 6.76
        )

        for (unit, expectedMin, expectedMax) in unitCases {
            var drafts = Self.makeDrafts(
                vehicleType: .motorcycle,
                trackUsageMode: .mixedRoadAndTrack,
                usageUnit: unit,
                language: .en
            )

            // Mark service as .timeOnly to verify usageInterval stays nil even when AI supplies one.
            if let serviceIndex = drafts.firstIndex(where: { $0.category == .serviceTagliando }) {
                drafts[serviceIndex].triggerMode = .timeOnly
                drafts[serviceIndex].usageInterval = nil
                drafts[serviceIndex].timeIntervalMonths = 12
            }

            // Mark front tires as .usageOnly to verify timeIntervalMonths stays nil.
            if let tireIndex = drafts.firstIndex(where: { $0.category == .tiresFront }) {
                drafts[tireIndex].triggerMode = .usageOnly
                drafts[tireIndex].timeIntervalMonths = nil
            }

            let initialFrontPads = try #require(Self.draft(for: .brakePadsFront, in: drafts))
            let initialRearPads = try #require(Self.draft(for: .brakePadsRear, in: drafts))

            let mapped = SetupAdvisorAI.applyPlan(
                extremeLowHighPlan,
                to: drafts,
                trackUsageMode: .mixedRoadAndTrack,
                usageUnit: unit
            )

            let serviceDraft = try #require(Self.draft(for: .serviceTagliando, in: mapped.drafts))
            #expect(serviceDraft.triggerMode == .timeOnly)
            #expect(serviceDraft.usageInterval == nil)
            #expect(serviceDraft.timeIntervalMonths == 12)
            #expect(serviceDraft.trackWearMultiplier == 2.0)

            let frontPads = try #require(Self.draft(for: .brakePadsFront, in: mapped.drafts))
            #expect(frontPads.usageInterval == expectedMax)
            #expect(frontPads.trackWearMultiplier == initialFrontPads.trackWearMultiplier)
            #expect(frontPads.trackWearMultiplier == 4.0)

            let rearPads = try #require(Self.draft(for: .brakePadsRear, in: mapped.drafts))
            #expect(rearPads.usageInterval == initialRearPads.usageInterval)
            #expect(rearPads.trackWearMultiplier == initialRearPads.trackWearMultiplier)
            #expect(rearPads.trackWearMultiplier == 2.0)

            let frontTires = try #require(Self.draft(for: .tiresFront, in: mapped.drafts))
            #expect(frontTires.triggerMode == .usageOnly)
            #expect(frontTires.usageInterval == expectedMin)
            #expect(frontTires.timeIntervalMonths == nil)
            #expect(frontTires.trackWearMultiplier == 7.0)
        }
    }

    @Test("User-disabled component is never overwritten unless overwriteDisabled is explicitly true")
    func disabledComponentProtection() async throws {
        var drafts = Self.makeDrafts(
            vehicleType: .car,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            language: .en
        )

        let frontPadIndex = try #require(drafts.firstIndex(where: { $0.category == .brakePadsFront }))
        drafts[frontPadIndex].isIncluded = false
        drafts[frontPadIndex].usageInterval = 12_345
        drafts[frontPadIndex].trackWearMultiplier = 2.5
        let disabledPadID = drafts[frontPadIndex].id

        let plan = SetupAdvisorPlan(
            serviceIntervalUsage: 10_000,
            serviceIntervalMonths: 12,
            brakePadsFrontUsage: 20_000,
            brakePadsRearUsage: 35_000,
            tiresUsage: 25_000,
            tiresMonths: 36,
            serviceTrackMultiplier: 4.5,
            brakePadsTrackMultiplier: 5.5,
            tiresTrackMultiplier: 6.0,
            keyChecks: ["Check pad thickness", "Check brake fluid boiling point"]
        )

        let mockService = MockSetupLocalAIService(result: .success(plan))
        let advisor = SetupAdvisorAI(aiService: mockService)
        let request = SetupAdvisorRequest(
            vehicleType: .car,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            brand: "BMW",
            model: "M2",
            year: 2024,
            language: .en
        )

        let result = try await advisor.advise(request: request, currentDrafts: drafts)
        let protectedPads = try #require(Self.draft(for: .brakePadsFront, in: result.updatedDrafts))

        #expect(protectedPads.isIncluded == false)
        #expect(protectedPads.usageInterval == 12_345)
        #expect(protectedPads.trackWearMultiplier == 2.5)
        #expect(!result.updatedComponentIDs.contains(disabledPadID))

        // Explicit overwriteDisabled: true updates the disabled draft when caller opts in.
        let overwritten = SetupAdvisorAI.applyPlan(
            plan,
            to: drafts,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            overwriteDisabled: true
        )
        let overwrittenPads = try #require(Self.draft(for: .brakePadsFront, in: overwritten.drafts))
        #expect(overwrittenPads.isIncluded == false)
        #expect(overwrittenPads.usageInterval == 20_000)
        #expect(overwrittenPads.trackWearMultiplier == 5.5)
        #expect(overwritten.updatedIDs.contains(disabledPadID))
    }

    @Test("Unavailable status and model error fallbacks surface exact AIServiceError cases")
    func unavailableAndErrorFallbacks() async {
        let drafts = Self.makeDrafts(
            vehicleType: .motorcycle,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            language: .en
        )
        let request = SetupAdvisorRequest(
            vehicleType: .motorcycle,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            brand: "Honda",
            model: "CBR600RR",
            year: 2024,
            language: .en
        )

        let recorder = SetupAdvisorCallRecorder()
        let unavailableAdvisor = SetupAdvisorAI(
            aiService: MockSetupLocalAIService(
                availability: .unavailable(.appleIntelligenceNotEnabled),
                result: .success(SetupAdvisorPlan()),
                recorder: recorder
            )
        )

        #expect(unavailableAdvisor.availability() == .unavailable(.appleIntelligenceNotEnabled))

        await #expect(throws: AIServiceError.unavailable(.appleIntelligenceNotEnabled)) {
            _ = try await unavailableAdvisor.advise(request: request, currentDrafts: drafts)
        }
        let recordedWhenUnavailable = await recorder.recordedRequests()
        #expect(recordedWhenUnavailable.isEmpty)

        let errorCases: [AIServiceError] = [
            .refused,
            .guardrailViolation,
            .contextWindowExceeded
        ]

        for expectedError in errorCases {
            let failingAdvisor = SetupAdvisorAI(
                aiService: MockSetupLocalAIService(
                    availability: .available,
                    result: .failure(expectedError)
                )
            )
            #expect(failingAdvisor.availability() == .available)

            await #expect(throws: expectedError) {
                _ = try await failingAdvisor.advise(request: request, currentDrafts: drafts)
            }
        }
    }

    @Test("A model that never answers throws timedOut in time; the busy Setup Advisor gate throws at once")
    func stuckModelTimesOut() async throws {
        let drafts = Self.makeDrafts(vehicleType: .car, trackUsageMode: .roadOnly, usageUnit: .kilometers, language: .en)
        let request = SetupAdvisorRequest(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            brand: "TESTBRAND",
            model: "TESTMODEL",
            year: 2020
        )
        let gate = OnDeviceAIGate()
        let advisor = SetupAdvisorAI(aiService: StuckLocalAIService(), aiTimeout: .milliseconds(200), aiGate: gate)
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: AIServiceError.timedOut) {
            try await advisor.advise(request: request, currentDrafts: drafts)
        }
        #expect(start.duration(to: clock.now) < .seconds(5))

        let busyStart = clock.now
        let patient = SetupAdvisorAI(aiService: StuckLocalAIService(), aiTimeout: .seconds(30), aiGate: gate)
        await #expect(throws: AIServiceError.timedOut) {
            try await patient.advise(request: request, currentDrafts: drafts)
        }
        #expect(busyStart.duration(to: clock.now) < .seconds(1))
    }

    @Test("An unavailable model still throws unavailable, never timedOut, and never takes the gate")
    func unavailableModelDoesNotTimeOut() async {
        let gate = OnDeviceAIGate()
        let advisor = SetupAdvisorAI(
            aiService: MockSetupLocalAIService(
                availability: .unavailable(.modelNotReady),
                result: .failure(.unavailable(.modelNotReady))
            ),
            aiTimeout: .milliseconds(200),
            aiGate: gate
        )
        let request = SetupAdvisorRequest(
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            brand: "",
            model: "",
            year: 2020
        )
        await #expect(throws: AIServiceError.unavailable(.modelNotReady)) {
            try await advisor.advise(request: request, currentDrafts: [])
        }
        #expect(!gate.isBusy)
    }
}
