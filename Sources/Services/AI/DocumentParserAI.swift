import Foundation
import ImageIO
import PDFKit
import UIKit
import Vision

/// Structured metadata extracted from a vehicle registration document (Libretto di Circolazione)
/// by Apple Intelligence (`FoundationModels`) to pre-fill editable onboarding/detail fields.
struct ParsedRegistrationDocument: Sendable, Equatable {
    var brand: String?
    var model: String?
    var year: Int?
    var licensePlate: String?
    var vin: String?
    var registrationDate: Date?
}

/// Structured metadata extracted from an insurance certificate or road tax receipt
/// (deterministic label parsing first, Apple Intelligence second) to pre-fill editable deadline fields.
struct ParsedDeadlineDocument: Sendable, Equatable {
    var expiryDate: Date?
    var cost: Double?
    var providerName: String?
    var policyOrContractNumber: String?
    /// Date the premium or tax was paid. Written to the notes, never stored as a due date.
    var paymentDate: Date?
    /// Insurance agency, broker or intermediary. Written to the notes; the provider is the insurer.
    var intermediaryName: String?
}

/// One Vision text observation: its text and normalized bounding box (origin bottom-left).
struct OCRTextBox: Sendable, Equatable {
    var text: String
    var boundingBox: CGRect
}

/// Extracts plain text from PDF documents (embedded text + Vision OCR fallback on rendered pages)
/// and from photos via Vision OCR (`it-IT`, `en-US`, `en-GB`).
enum DocumentTextExtractor: Sendable {
    static func extractText(fromPDFData data: Data) async -> String {
        guard let document = PDFDocument(data: data), document.pageCount > 0 else {
            return ""
        }

        let maxPages = min(3, document.pageCount)
        var embeddedChunks: [String] = []
        for index in 0..<maxPages {
            if let page = document.page(at: index),
               let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                embeddedChunks.append(text)
            }
        }
        let combinedEmbedded = embeddedChunks.joined(separator: "\n")
        if combinedEmbedded.count >= 40 {
            return combinedEmbedded
        }

        var ocrChunks: [String] = []
        for index in 0..<maxPages {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.0
            let targetSize = CGSize(
                width: max(100, bounds.width * scale),
                height: max(100, bounds.height * scale)
            )
            let thumbnail = page.thumbnail(of: targetSize, for: .mediaBox)
            if let cgImage = thumbnail.cgImage {
                let text = await recognizeText(in: cgImage)
                if !text.isEmpty {
                    ocrChunks.append(text)
                }
            }
        }
        return ocrChunks.joined(separator: "\n")
    }

    static func extractText(fromImageData data: Data) async -> String {
        guard let cgImage = decodeOrientedImage(from: data) else {
            return ""
        }
        return await recognizeText(in: cgImage)
    }

    /// Decodes an image with its EXIF orientation applied (portrait photos come out upright),
    /// capped at `maxDimension` pixels on the long side. Nil for unreadable data.
    static func decodeOrientedImage(from data: Data, maxDimension: CGFloat = 4096) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxDimension),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              image.width > 0,
              image.height > 0
        else {
            return nil
        }
        return image
    }

    /// Groups OCR observations into visual rows (top to bottom) and joins each row left to right
    /// with two spaces, so a label and the value printed to its right stay on one line.
    /// Two observations share a row when their vertical centres differ by at most half a line height.
    static func orderedLines(_ boxes: [OCRTextBox]) -> [String] {
        let sorted = boxes
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        var rows: [[OCRTextBox]] = []
        var rowMidY: CGFloat = 0
        var rowHeight: CGFloat = 0
        for box in sorted {
            let tolerance = max(rowHeight, box.boundingBox.height) * 0.5
            if !rows.isEmpty, abs(rowMidY - box.boundingBox.midY) <= tolerance {
                rows[rows.count - 1].append(box)
            } else {
                rows.append([box])
                rowMidY = box.boundingBox.midY
                rowHeight = box.boundingBox.height
            }
        }
        return rows.map { row in
            row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .map { $0.text.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "  ")
        }
    }

    private static func recognizeText(in cgImage: CGImage) async -> String {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["it-IT", "en-US", "en-GB"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                let boxes = (request.results ?? []).compactMap { observation -> OCRTextBox? in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    return OCRTextBox(text: candidate.string, boundingBox: observation.boundingBox)
                }
                return DocumentTextExtractor.orderedLines(boxes).joined(separator: "\n")
            } catch {
                return ""
            }
        }.value
    }
}

/// On-device parsing of vehicle registration, insurance and road tax documents.
/// Deterministic label parsing always runs (also without Apple Intelligence). The AI only fills fields the
/// rules did not find, is skipped when they found the essential ones, and is waited for at most
/// `DocumentAIRequest.defaultTimeout`; deterministic values win.
enum DocumentParserAI: Sendable {
    static func parseRegistration(
        data: Data,
        isPDF: Bool,
        aiService: any LocalAIServiceProviding,
        language: AppLanguage
    ) async -> ParsedRegistrationDocument? {
        let text = isPDF
            ? await DocumentTextExtractor.extractText(fromPDFData: data)
            : await DocumentTextExtractor.extractText(fromImageData: data)
        return await parseRegistration(ocrText: text, aiService: aiService, language: language)
    }

    /// Testable entry point: deterministic (B)/(D.1)/(D.3) parsing first, optional AI second (at most
    /// `aiTimeout`), deterministic values win. Works when Apple Intelligence is unavailable or stuck.
    static func parseRegistration(
        ocrText: String,
        aiService: any LocalAIServiceProviding,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current,
        aiTimeout: Duration = DocumentAIRequest.defaultTimeout,
        aiGate: DocumentAIGate = .shared
    ) async -> ParsedRegistrationDocument? {
        let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let deterministic = RegistrationTextParser.parse(trimmed, referenceDate: referenceDate, calendar: calendar)
        var aiResult: ParsedRegistrationDocument?
        if aiService.availability() == .available {
            aiResult = await DocumentAIRequest.run(timeout: aiTimeout, gate: aiGate) {
                try await aiService.parseRegistrationDocument(ocrText: trimmed, language: language)
            }
        }
        return RegistrationTextParser.merge(
            deterministic: deterministic,
            ai: aiResult,
            ocrText: trimmed,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    static func parseDeadline(
        data: Data,
        isPDF: Bool,
        kind: DeadlineKind,
        aiService: any LocalAIServiceProviding,
        language: AppLanguage
    ) async -> ParsedDeadlineDocument? {
        guard kind == .assicurazione || kind == .bollo else { return nil }
        let text = isPDF
            ? await DocumentTextExtractor.extractText(fromPDFData: data)
            : await DocumentTextExtractor.extractText(fromImageData: data)
        return await parseDeadline(ocrText: text, kind: kind, aiService: aiService, language: language)
    }

    /// Testable entry point: Italian label parsing first; the AI only when essential fields are missing,
    /// waited for at most `aiTimeout`; deterministic values win.
    /// Insurance and road tax only; nil for other kinds or when nothing usable is found.
    static func parseDeadline(
        ocrText: String,
        kind: DeadlineKind,
        aiService: any LocalAIServiceProviding,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current,
        aiTimeout: Duration = DocumentAIRequest.defaultTimeout,
        aiGate: DocumentAIGate = .shared
    ) async -> ParsedDeadlineDocument? {
        let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let deterministic: ParsedDeadlineDocument
        switch kind {
        case .assicurazione:
            deterministic = DeadlineDocumentMerge.document(
                from: InsuranceTextParser.parse(trimmed, referenceDate: referenceDate, calendar: calendar)
            )
        case .bollo:
            deterministic = DeadlineDocumentMerge.document(
                from: RoadTaxReceiptTextParser.parse(trimmed, referenceDate: referenceDate, calendar: calendar)
            )
        case .revisione, .warrantyManufacturer, .warrantyExtended, .custom:
            return nil
        }
        var aiResult: ParsedDeadlineDocument?
        if !DeadlineDocumentMerge.hasEssentialFields(deterministic, kind: kind),
           aiService.availability() == .available {
            aiResult = await DocumentAIRequest.run(timeout: aiTimeout, gate: aiGate) {
                try await aiService.parseInsuranceOrTaxDocument(ocrText: trimmed, kind: kind, language: language)
            }
        }
        return DeadlineDocumentMerge.merge(
            deterministic: deterministic,
            ai: aiResult,
            kind: kind,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }
}
