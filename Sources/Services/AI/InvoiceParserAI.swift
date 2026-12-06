import CoreGraphics
import Foundation

/// Input document payload accepted by `InvoiceParserAI`.
enum InvoiceDocumentInput: Sendable, Hashable {
    case imageData(Data)
    case pdfData(Data)
}

/// Complete outcome of an invoice parsing run, preserving offline OCR text and any saved scan attachment
/// even when on-device `FoundationModels` is unavailable or fails.
struct InvoiceParseResult: Sendable, Hashable {
    let ocrResult: InvoiceOCRResult
    let parsedData: ParsedInvoiceData?
    let prefill: ServiceLogAIPrefill
    let aiError: AIServiceError?

    /// Returns `true` when structured AI extraction succeeded.
    var didRunStructuredAI: Bool {
        parsedData != nil
    }

    init(
        ocrResult: InvoiceOCRResult,
        parsedData: ParsedInvoiceData?,
        prefill: ServiceLogAIPrefill,
        aiError: AIServiceError?
    ) {
        self.ocrResult = ocrResult
        self.parsedData = parsedData
        self.prefill = prefill
        self.aiError = aiError
    }
}

/// Orchestrates offline `Vision`/`PDFKit` invoice OCR, `LocalMediaStore` attachment persistence,
/// on-device `FoundationModels` structured extraction, and deterministic `ServiceLogAIPrefill` mapping.
struct InvoiceParserAI: Sendable {
    static let defaultMaxPDFPages = InvoiceOCRService.defaultMaxPDFPages
    static let defaultAttachmentSubdirectory = "service-logs"
    static let defaultAttachmentMaxPixelSize: CGFloat = 1024
    static let fallbackNotesMaxTokens = 600

    let aiService: any LocalAIServiceProviding
    let ocrService: any InvoiceOCRProviding
    let mediaStore: LocalMediaStore
    let aiTimeout: Duration
    let aiGate: OnDeviceAIGate

    init(
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        ocrService: any InvoiceOCRProviding = InvoiceOCRService.shared,
        mediaStore: LocalMediaStore = LocalMediaStore.shared,
        aiTimeout: Duration = OnDeviceAIRequest.defaultTimeout,
        aiGate: OnDeviceAIGate = .invoice
    ) {
        self.aiService = aiService
        self.ocrService = ocrService
        self.mediaStore = mediaStore
        self.aiTimeout = aiTimeout
        self.aiGate = aiGate
    }

    /// Extracts text from an image or PDF invoice, optionally persists a scan attachment in `LocalMediaStore`,
    /// runs structured AI extraction if available, and degrades gracefully to offline OCR notes on AI failure.
    func parseInvoice(
        input: InvoiceDocumentInput,
        vehicleContext: AIVehicleContext,
        language: AppLanguage,
        attachDocumentImage: Bool = true,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async throws -> InvoiceParseResult {
        let ocrResult: InvoiceOCRResult
        switch input {
        case .imageData(let data):
            ocrResult = try await ocrService.recognizeText(fromImageData: data)
        case .pdfData(let data):
            ocrResult = try await ocrService.recognizeText(
                fromPDFData: data,
                maxPages: Self.defaultMaxPDFPages
            )
        }

        let attachmentPaths = await persistAttachmentIfRequested(
            for: input,
            attachDocumentImage: attachDocumentImage
        )

        if case .unavailable(let reason) = aiService.availability() {
            let fallbackPrefill = makeFallbackPrefill(
                ocrText: ocrResult.text,
                attachmentPaths: attachmentPaths
            )
            return InvoiceParseResult(
                ocrResult: ocrResult,
                parsedData: nil,
                prefill: fallbackPrefill,
                aiError: .unavailable(reason)
            )
        }

        do {
            let service = aiService
            let recognizedText = ocrResult.text
            let parsed = try await OnDeviceAIRequest.perform(timeout: aiTimeout, gate: aiGate) {
                try await service.parseInvoice(
                    ocrText: recognizedText,
                    vehicleContext: vehicleContext,
                    language: language
                )
            }
            let prefill = Self.makePrefill(
                from: parsed,
                ocrText: ocrResult.text,
                vehicleContext: vehicleContext,
                attachmentPaths: attachmentPaths,
                referenceDate: referenceDate,
                calendar: calendar
            )
            return InvoiceParseResult(
                ocrResult: ocrResult,
                parsedData: parsed,
                prefill: prefill,
                aiError: nil
            )
        } catch let cancellationError as CancellationError {
            throw cancellationError
        } catch let aiError as AIServiceError {
            let fallbackPrefill = makeFallbackPrefill(
                ocrText: ocrResult.text,
                attachmentPaths: attachmentPaths
            )
            return InvoiceParseResult(
                ocrResult: ocrResult,
                parsedData: nil,
                prefill: fallbackPrefill,
                aiError: aiError
            )
        } catch {
            let fallbackPrefill = makeFallbackPrefill(
                ocrText: ocrResult.text,
                attachmentPaths: attachmentPaths
            )
            return InvoiceParseResult(
                ocrResult: ocrResult,
                parsedData: nil,
                prefill: fallbackPrefill,
                aiError: .generationFailed(error.localizedDescription)
            )
        }
    }

    /// Maps structured `ParsedInvoiceData` and raw OCR text into a validated `ServiceLogAIPrefill`.
    static func makePrefill(
        from parsed: ParsedInvoiceData,
        ocrText: String,
        vehicleContext: AIVehicleContext,
        attachmentPaths: [String] = [],
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ServiceLogAIPrefill {
        let parsedDate = AIParsingHelpers.parseDate(
            parsed.isoDate,
            referenceDate: referenceDate,
            calendar: calendar
        )
        let sanitizedCounter = sanitizedNonNegative(parsed.counterAtService)
        let resolvedCosts = AIParsingHelpers.resolveCostFields(
            partsCost: parsed.partsCost,
            laborCost: parsed.laborCost,
            totalCost: parsed.totalCost
        )

        let effectiveCategory = parsed.category ?? .ordinary
        let matchedComponentIDs: [UUID] = if ServiceLogEngine.suggestsComponents(effectiveCategory) {
            AIParsingHelpers.matchComponentIDs(
                from: parsed.matchedComponentNames,
                searchFallbackText: ocrText,
                in: vehicleContext.components
            )
        } else {
            []
        }

        let resolvedNotes = AIParsingHelpers.sanitizedOptionalText(parsed.notes)
            ?? fallbackOCRNotes(ocrText)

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
            symptomDescription: AIParsingHelpers.sanitizedOptionalText(parsed.symptomDescription),
            claimNumber: AIParsingHelpers.sanitizedOptionalText(parsed.claimNumber),
            notes: resolvedNotes,
            attachmentPaths: sanitizedUniquePaths(attachmentPaths)
        )
    }

    /// Normalizes and bounds raw OCR text for safe display and storage inside `ServiceLog.notes`.
    static func fallbackOCRNotes(_ ocrText: String) -> String? {
        let truncated = AIPromptBudget.truncate(ocrText, maxTokens: fallbackNotesMaxTokens)
        return AIParsingHelpers.sanitizedOptionalText(truncated)
    }

    // MARK: - Private Helpers

    private func persistAttachmentIfRequested(
        for input: InvoiceDocumentInput,
        attachDocumentImage: Bool
    ) async -> [String] {
        guard attachDocumentImage else {
            return []
        }

        let savedPath: String?
        switch input {
        case .imageData(let data):
            savedPath = try? await mediaStore.saveImageData(
                data,
                subdirectory: Self.defaultAttachmentSubdirectory,
                maxPixelSize: Self.defaultAttachmentMaxPixelSize
            )
        case .pdfData(let data):
            if let jpegData = try? await ocrService.renderFirstPDFPageJPEG(
                fromPDFData: data,
                maxDimension: Self.defaultAttachmentMaxPixelSize
            ) {
                savedPath = try? await mediaStore.saveImageData(
                    jpegData,
                    subdirectory: Self.defaultAttachmentSubdirectory,
                    maxPixelSize: Self.defaultAttachmentMaxPixelSize
                )
            } else {
                savedPath = nil
            }
        }

        if let savedPath, let cleanPath = AIParsingHelpers.sanitizedOptionalText(savedPath) {
            return [cleanPath]
        }
        return []
    }

    private func makeFallbackPrefill(
        ocrText: String,
        attachmentPaths: [String]
    ) -> ServiceLogAIPrefill {
        ServiceLogAIPrefill(
            notes: Self.fallbackOCRNotes(ocrText),
            attachmentPaths: Self.sanitizedUniquePaths(attachmentPaths)
        )
    }

    private static func sanitizedNonNegative(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else {
            return nil
        }
        return value == 0 ? 0 : value
    }

    private static func sanitizedUniquePaths(_ rawPaths: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for rawPath in rawPaths {
            guard let clean = AIParsingHelpers.sanitizedOptionalText(rawPath),
                  seen.insert(clean).inserted else {
                continue
            }
            result.append(clean)
        }
        return result
    }
}
