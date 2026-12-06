import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Overstint

@Suite("InvoiceParserAI", .serialized)
struct InvoiceParserAITests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private actor InvoiceMockRecorder {
        var recordedLanguages: [AppLanguage] = []
        var recordedOCRTexts: [String] = []
        var parseCallCount = 0

        func recordParseCall(language: AppLanguage, ocrText: String) {
            parseCallCount += 1
            recordedLanguages.append(language)
            recordedOCRTexts.append(ocrText)
        }
    }

    private struct MockInvoiceAIService: LocalAIServiceProviding {
        enum Outcome: Sendable {
            case success(ParsedInvoiceData)
            case failure(AIServiceError)
        }

        let status: AIAvailabilityStatus
        let outcome: Outcome
        let recorder: InvoiceMockRecorder?

        init(
            status: AIAvailabilityStatus = .available,
            outcome: Outcome,
            recorder: InvoiceMockRecorder? = nil
        ) {
            self.status = status
            self.outcome = outcome
            self.recorder = recorder
        }

        func availability() -> AIAvailabilityStatus {
            status
        }

        func currentPromptLanguageInstruction(for language: AppLanguage) -> String {
            AIPromptBudget.languageInstruction(for: language)
        }

        func suggestMaintenancePlan(_ request: SetupAdvisorRequest) async throws -> SetupAdvisorPlan {
            SetupAdvisorPlan()
        }

        func parseInvoice(
            ocrText: String,
            vehicleContext: AIVehicleContext,
            language: AppLanguage
        ) async throws -> ParsedInvoiceData {
            await recorder?.recordParseCall(language: language, ocrText: ocrText)
            if case .unavailable(let reason) = status {
                throw AIServiceError.unavailable(reason)
            }
            switch outcome {
            case .success(let parsed):
                return parsed
            case .failure(let error):
                throw error
            }
        }

        func parseQuickEntry(
            text: String,
            vehicleContext: AIVehicleContext,
            language: AppLanguage
        ) async throws -> QuickEntryParsedData {
            QuickEntryParsedData()
        }
    }

    private struct MockInvoiceOCRService: InvoiceOCRProviding {
        enum Behavior: Sendable {
            case success(InvoiceOCRResult, pdfPreviewJPEG: Data? = nil)
            case failure(InvoiceOCRError)
        }

        let behavior: Behavior

        func recognizeText(fromImageData data: Data) async throws -> InvoiceOCRResult {
            switch behavior {
            case .success(let result, _):
                return result
            case .failure(let error):
                throw error
            }
        }

        func recognizeText(fromPDFData data: Data, maxPages: Int) async throws -> InvoiceOCRResult {
            switch behavior {
            case .success(let result, _):
                return result
            case .failure(let error):
                throw error
            }
        }

        func renderFirstPDFPageJPEG(fromPDFData data: Data, maxDimension: CGFloat) async throws -> Data {
            switch behavior {
            case .success(_, let previewData):
                if let previewData {
                    return previewData
                }
                throw InvoiceOCRError.invalidPDFData
            case .failure(let error):
                throw error
            }
        }
    }

    private static func makeTempMediaDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Overstint-InvoiceParserAITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func makeSampleImageData(asJPEG: Bool = true) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format)
        let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        if asJPEG {
            return try #require(image.jpegData(compressionQuality: 0.9))
        }
        return try #require(image.pngData())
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

    @Test("Italian ordinary service image invoice maps prefill, matches components, and persists attachment")
    func italianOrdinaryImageInvoiceHappyPath() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mediaStore = LocalMediaStore(baseDirectory: tempDir)
        let oilComponent = AIComponentContext(name: "Engine Oil & Filter", category: .serviceTagliando)
        let frontPads = AIComponentContext(name: "Front Brake Pads", category: .brakePadsFront)
        let vehicleContext = AIVehicleContext(
            name: "Ducati Hypermotard 950",
            vehicleType: .motorcycle,
            trackUsageMode: .mixedRoadAndTrack,
            usageUnit: .kilometers,
            brand: "Ducati",
            model: "Hypermotard 950",
            year: 2024,
            currentCounter: 24_000,
            components: [oilComponent, frontPads]
        )

        let ocrText = """
        OFFICINA ROSSI SRL
        Data: 2026-05-14
        Km: 24.500
        Cambio olio Motul 300V e filtro olio
        Ricambi: 115.00 EUR
        Manodopera: 75.00 EUR
        Totale: 190.00 EUR
        """
        let expectedParsed = ParsedInvoiceData(
            category: .ordinary,
            title: "Tagliando olio motore",
            isoDate: "2026-05-14",
            counterAtService: 24_500,
            performedBy: .workshop,
            workshopName: "Officina Rossi Srl",
            partsCost: 115,
            laborCost: 75,
            totalCost: 190,
            matchedComponentNames: ["Olio motore"]
        )

        let recorder = InvoiceMockRecorder()
        let parser = InvoiceParserAI(
            aiService: MockInvoiceAIService(status: .available, outcome: .success(expectedParsed), recorder: recorder),
            ocrService: MockInvoiceOCRService(
                behavior: .success(InvoiceOCRResult(text: ocrText, pageCount: 1, usedEmbeddedPDFText: false))
            ),
            mediaStore: mediaStore
        )

        let imageData = try Self.makeSampleImageData(asJPEG: true)
        let result = try await parser.parseInvoice(
            input: .imageData(imageData),
            vehicleContext: vehicleContext,
            language: .it,
            calendar: Self.utcCalendar
        )

        #expect(result.didRunStructuredAI == true)
        #expect(result.aiError == nil)
        #expect(result.parsedData == expectedParsed)
        #expect(result.ocrResult.text == ocrText)

        let expectedDate = try Self.makeDate(year: 2026, month: 5, day: 14)
        let expectedComponentIDs: [UUID] = [oilComponent.id]
        let expectedLanguages: [AppLanguage] = [.it]

        #expect(result.prefill.category == .ordinary)
        #expect(result.prefill.title == "Tagliando olio motore")
        #expect(result.prefill.date == expectedDate)
        #expect(result.prefill.counterAtService == 24_500)
        #expect(result.prefill.performedBy == .workshop)
        #expect(result.prefill.workshopName == "Officina Rossi Srl")
        #expect(result.prefill.partsCost == 115)
        #expect(result.prefill.laborCost == 75)
        #expect(result.prefill.totalCostOverride == nil)
        #expect(result.prefill.matchedComponentIDs == expectedComponentIDs)
        #expect(result.prefill.notes?.contains("OFFICINA ROSSI SRL") == true)
        #expect(result.prefill.attachmentPaths.count == 1)

        let savedPath = try #require(result.prefill.attachmentPaths.first)
        let existsOnDisk = await mediaStore.exists(relativePath: savedPath)
        let recordedLanguages = await recorder.recordedLanguages
        #expect(savedPath.hasPrefix("service-logs/"))
        #expect(existsOnDisk)
        #expect(recordedLanguages == expectedLanguages)
    }

    @Test("English lump-sum unexpected repair PDF invoice sets totalCostOverride, skips component matches, and saves PDF JPEG preview")
    func englishLumpSumUnexpectedRepairPDFInvoice() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mediaStore = LocalMediaStore(baseDirectory: tempDir)
        let oilComponent = AIComponentContext(name: "Scheduled Service", category: .serviceTagliando)
        let vehicleContext = AIVehicleContext(
            name: "BMW M3",
            vehicleType: .car,
            trackUsageMode: .roadOnly,
            usageUnit: .kilometers,
            brand: "BMW",
            model: "M3",
            year: 2023,
            currentCounter: 30_000,
            components: [oilComponent]
        )

        let pdfOCRResult = InvoiceOCRResult(
            text: "Bavaria Motors - Invoice #442 - Coolant leak from water pump - Total 420.00 EUR",
            pageCount: 2,
            usedEmbeddedPDFText: true
        )
        let parsedRepair = ParsedInvoiceData(
            category: .unexpectedRepair,
            title: "Water pump replacement",
            isoDate: "2026-06-02",
            counterAtService: 31_200,
            performedBy: .authorizedDealer,
            workshopName: "Bavaria Motors",
            partsCost: nil,
            laborCost: nil,
            totalCost: 420,
            matchedComponentNames: ["Scheduled Service"],
            symptomDescription: "Coolant leak from water pump",
            notes: "Replaced mechanical seal and refilled coolant"
        )

        let previewJPEG = try Self.makeSampleImageData(asJPEG: true)
        let recorder = InvoiceMockRecorder()
        let parser = InvoiceParserAI(
            aiService: MockInvoiceAIService(status: .available, outcome: .success(parsedRepair), recorder: recorder),
            ocrService: MockInvoiceOCRService(
                behavior: .success(pdfOCRResult, pdfPreviewJPEG: previewJPEG)
            ),
            mediaStore: mediaStore
        )

        let dummyPDFData = Data("%PDF-1.4\n".utf8)
        let result = try await parser.parseInvoice(
            input: .pdfData(dummyPDFData),
            vehicleContext: vehicleContext,
            language: .en,
            calendar: Self.utcCalendar
        )

        let expectedLanguages: [AppLanguage] = [.en]
        #expect(result.didRunStructuredAI == true)
        #expect(result.aiError == nil)
        #expect(result.ocrResult == pdfOCRResult)
        #expect(result.prefill.category == .unexpectedRepair)
        #expect(result.prefill.performedBy == .authorizedDealer)
        #expect(result.prefill.partsCost == nil)
        #expect(result.prefill.laborCost == nil)
        #expect(result.prefill.totalCostOverride == 420)
        #expect(result.prefill.symptomDescription == "Coolant leak from water pump")
        #expect(result.prefill.notes == "Replaced mechanical seal and refilled coolant")
        #expect(result.prefill.matchedComponentIDs.isEmpty)
        #expect(result.prefill.attachmentPaths.count == 1)

        let savedPath = try #require(result.prefill.attachmentPaths.first)
        let existsOnDisk = await mediaStore.exists(relativePath: savedPath)
        let recordedLanguages = await recorder.recordedLanguages
        #expect(savedPath.hasPrefix("service-logs/"))
        #expect(existsOnDisk)
        #expect(recordedLanguages == expectedLanguages)
    }

    @Test("Unavailable Apple Intelligence degrades gracefully preserving OCR text and scan attachment")
    func appleIntelligenceUnavailableFallback() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mediaStore = LocalMediaStore(baseDirectory: tempDir)
        let vehicleContext = AIVehicleContext(name: "Daily Scooter", vehicleType: .scooter)
        let ocrText = "MOTO SERVICE ROMA\nData: 2026-07-08\nTagliando completo 140 EUR"

        let recorder = InvoiceMockRecorder()
        let parser = InvoiceParserAI(
            aiService: MockInvoiceAIService(
                status: .unavailable(.deviceNotEligible),
                outcome: .failure(.unavailable(.deviceNotEligible)),
                recorder: recorder
            ),
            ocrService: MockInvoiceOCRService(
                behavior: .success(InvoiceOCRResult(text: ocrText, pageCount: 1, usedEmbeddedPDFText: false))
            ),
            mediaStore: mediaStore
        )

        let imageData = try Self.makeSampleImageData(asJPEG: false)
        let result = try await parser.parseInvoice(
            input: .imageData(imageData),
            vehicleContext: vehicleContext,
            language: .it,
            calendar: Self.utcCalendar
        )

        #expect(result.didRunStructuredAI == false)
        #expect(result.parsedData == nil)
        #expect(result.aiError == .unavailable(.deviceNotEligible))
        #expect(result.ocrResult.text == ocrText)
        #expect(result.prefill.notes == ocrText)
        #expect(result.prefill.attachmentPaths.count == 1)

        let savedPath = try #require(result.prefill.attachmentPaths.first)
        let existsOnDisk = await mediaStore.exists(relativePath: savedPath)
        let parseCallCount = await recorder.parseCallCount
        #expect(existsOnDisk)
        #expect(parseCallCount == 0)
    }

    @Test("AI generation errors preserve OCR result, notes, and saved attachment without throwing")
    func aiGenerationErrorsFallbackGracefully() async throws {
        let generationErrors: [AIServiceError] = [
            .refused,
            .contextWindowExceeded,
            .decodingFailed
        ]
        let ocrText = "Workshop Invoice #901\nOil + Brake Fluid\nTotal: 210.00 EUR"
        let vehicleContext = AIVehicleContext(name: "Track Bike", vehicleType: .motorcycle)
        let imageData = try Self.makeSampleImageData(asJPEG: true)

        for expectedError in generationErrors {
            let tempDir = try Self.makeTempMediaDirectory()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let mediaStore = LocalMediaStore(baseDirectory: tempDir)
            let parser = InvoiceParserAI(
                aiService: MockInvoiceAIService(status: .available, outcome: .failure(expectedError)),
                ocrService: MockInvoiceOCRService(
                    behavior: .success(InvoiceOCRResult(text: ocrText, pageCount: 1, usedEmbeddedPDFText: false))
                ),
                mediaStore: mediaStore
            )

            let result = try await parser.parseInvoice(
                input: .imageData(imageData),
                vehicleContext: vehicleContext,
                language: .en,
                calendar: Self.utcCalendar
            )

            #expect(result.didRunStructuredAI == false)
            #expect(result.parsedData == nil)
            #expect(result.aiError == expectedError)
            #expect(result.ocrResult.text == ocrText)
            #expect(result.prefill.notes == ocrText)
            #expect(result.prefill.attachmentPaths.count == 1)

            let savedPath = try #require(result.prefill.attachmentPaths.first)
            let existsOnDisk = await mediaStore.exists(relativePath: savedPath)
            #expect(existsOnDisk)
        }
    }

    @Test("OCR error propagates directly and writes zero attachment files")
    func ocrErrorPropagationWritesZeroAttachments() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mediaStore = LocalMediaStore(baseDirectory: tempDir)
        let vehicleContext = AIVehicleContext(name: "Daily Car", vehicleType: .car)
        let recorder = InvoiceMockRecorder()

        let parser = InvoiceParserAI(
            aiService: MockInvoiceAIService(
                status: .available,
                outcome: .success(ParsedInvoiceData()),
                recorder: recorder
            ),
            ocrService: MockInvoiceOCRService(behavior: .failure(.noTextDetected)),
            mediaStore: mediaStore
        )

        let imageData = try Self.makeSampleImageData(asJPEG: true)
        await #expect(throws: InvoiceOCRError.noTextDetected) {
            _ = try await parser.parseInvoice(
                input: .imageData(imageData),
                vehicleContext: vehicleContext,
                language: .en,
                calendar: Self.utcCalendar
            )
        }

        let createdSubpaths = try FileManager.default.subpathsOfDirectory(atPath: tempDir.path)
        let parseCallCount = await recorder.parseCallCount
        #expect(createdSubpaths.isEmpty)
        #expect(parseCallCount == 0)
    }

    @Test("attachDocumentImage false skips persistence and makePrefill sanitizes counters, warranty claims, and nil category")
    func attachmentOptOutAndPrefillSanitization() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mediaStore = LocalMediaStore(baseDirectory: tempDir)
        let chainComponent = AIComponentContext(name: "Chain & Sprockets", category: .chainDrive)
        let vehicleContext = AIVehicleContext(
            name: "Tuono V4",
            vehicleType: .motorcycle,
            components: [chainComponent]
        )

        let parsedWithNilCategory = ParsedInvoiceData(
            category: nil,
            title: "  Chain service  ",
            isoDate: "2026-09-10",
            counterAtService: -50,
            matchedComponentNames: ["Catena"],
            notes: "   "
        )

        let parser = InvoiceParserAI(
            aiService: MockInvoiceAIService(status: .available, outcome: .success(parsedWithNilCategory)),
            ocrService: MockInvoiceOCRService(
                behavior: .success(InvoiceOCRResult(text: "Cambio catena\n180 EUR", pageCount: 1, usedEmbeddedPDFText: false))
            ),
            mediaStore: mediaStore
        )

        let imageData = try Self.makeSampleImageData(asJPEG: true)
        let result = try await parser.parseInvoice(
            input: .imageData(imageData),
            vehicleContext: vehicleContext,
            language: .it,
            attachDocumentImage: false,
            calendar: Self.utcCalendar
        )

        let expectedChainIDs: [UUID] = [chainComponent.id]
        #expect(result.prefill.category == nil)
        #expect(result.prefill.title == "Chain service")
        #expect(result.prefill.counterAtService == nil)
        #expect(result.prefill.matchedComponentIDs == expectedChainIDs)
        #expect(result.prefill.notes == "Cambio catena\n180 EUR")
        #expect(result.prefill.attachmentPaths.isEmpty)

        let createdSubpaths = try FileManager.default.subpathsOfDirectory(atPath: tempDir.path)
        #expect(createdSubpaths.isEmpty)

        let warrantyParsed = ParsedInvoiceData(
            category: .warranty,
            title: "Recall stator replacement",
            counterAtService: .nan,
            matchedComponentNames: ["Chain & Sprockets"],
            claimNumber: " CLM-2026-88 "
        )
        let warrantyPrefill = InvoiceParserAI.makePrefill(
            from: warrantyParsed,
            ocrText: "Recall claim CLM-2026-88",
            vehicleContext: vehicleContext,
            attachmentPaths: [" service-logs/a.jpg ", "", "service-logs/a.jpg"],
            calendar: Self.utcCalendar
        )
        let expectedWarrantyPaths: [String] = ["service-logs/a.jpg"]
        #expect(warrantyPrefill.category == .warranty)
        #expect(warrantyPrefill.counterAtService == nil)
        #expect(warrantyPrefill.matchedComponentIDs.isEmpty)
        #expect(warrantyPrefill.claimNumber == "CLM-2026-88")
        #expect(warrantyPrefill.attachmentPaths == expectedWarrantyPaths)

        #expect(InvoiceParserAI.fallbackOCRNotes("   \n\t  ") == nil)
    }

    @Test("A model that never answers gives the OCR-notes fallback with timedOut; a busy gate does the same at once")
    func stuckModelFallsBackToOCRNotes() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let mediaStore = LocalMediaStore(baseDirectory: tempDir)
        let ocrText = "TEST OFFICINA\nTagliando TEST\nTotale: 120,00 EUR"
        let gate = OnDeviceAIGate()
        let parser = InvoiceParserAI(
            aiService: StuckLocalAIService(),
            ocrService: MockInvoiceOCRService(
                behavior: .success(InvoiceOCRResult(text: ocrText, pageCount: 1, usedEmbeddedPDFText: false))
            ),
            mediaStore: mediaStore,
            aiTimeout: .milliseconds(200),
            aiGate: gate
        )
        let vehicleContext = AIVehicleContext(name: "TEST CAR", vehicleType: .car)
        let imageData = try Self.makeSampleImageData(asJPEG: true)
        let clock = ContinuousClock()
        let start = clock.now
        let result = try await parser.parseInvoice(
            input: .imageData(imageData),
            vehicleContext: vehicleContext,
            language: .it,
            calendar: Self.utcCalendar
        )
        #expect(start.duration(to: clock.now) < .seconds(5))
        #expect(result.aiError == .timedOut)
        #expect(result.parsedData == nil)
        #expect(result.prefill.notes == ocrText)
        #expect(result.prefill.attachmentPaths.count == 1)

        let busyStart = clock.now
        let busy = try await parser.parseInvoice(
            input: .imageData(imageData),
            vehicleContext: vehicleContext,
            language: .it,
            attachDocumentImage: false,
            calendar: Self.utcCalendar
        )
        #expect(busyStart.duration(to: clock.now) < .seconds(1))
        #expect(busy.aiError == .timedOut)
        #expect(busy.prefill.notes == ocrText)
    }

    @Test("Cancelling a scan while the model is stuck rethrows CancellationError promptly")
    func cancelDuringStuckModel() async throws {
        let tempDir = try Self.makeTempMediaDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let parser = InvoiceParserAI(
            aiService: StuckLocalAIService(),
            ocrService: MockInvoiceOCRService(
                behavior: .success(InvoiceOCRResult(text: "TEST", pageCount: 1, usedEmbeddedPDFText: false))
            ),
            mediaStore: LocalMediaStore(baseDirectory: tempDir),
            aiTimeout: .seconds(30),
            aiGate: OnDeviceAIGate()
        )
        let imageData = try Self.makeSampleImageData(asJPEG: true)
        let task = Task {
            try await parser.parseInvoice(
                input: .imageData(imageData),
                vehicleContext: AIVehicleContext(name: "TEST CAR", vehicleType: .car),
                language: .en,
                attachDocumentImage: false
            )
        }
        try await Task.sleep(for: .milliseconds(200))
        let clock = ContinuousClock()
        let start = clock.now
        task.cancel()
        let outcome = await task.result
        #expect(start.duration(to: clock.now) < .seconds(5))
        switch outcome {
        case .success:
            Issue.record("A cancelled scan must not return a result")
        case .failure(let error):
            #expect(error is CancellationError)
        }
    }
}
