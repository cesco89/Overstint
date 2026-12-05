import Foundation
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
/// by Apple Intelligence (`FoundationModels`) to pre-fill editable deadline fields.
struct ParsedDeadlineDocument: Sendable, Equatable {
    var expiryDate: Date?
    var cost: Double?
    var providerName: String?
    var policyOrContractNumber: String?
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
        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            return ""
        }
        return await recognizeText(in: cgImage)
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
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                return lines.joined(separator: "\n")
            } catch {
                return ""
            }
        }.value
    }
}

/// On-device parsing of vehicle registration & insurance/road-tax documents.
/// Registration parsing reads field markers deterministically and works without Apple Intelligence;
/// deadline parsing returns `nil` when it is unavailable so manual entry remains untouched.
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

    /// Testable entry point: deterministic (B)/(D.1)/(D.3) parsing first, optional AI second,
    /// deterministic values win. Works when Apple Intelligence is unavailable.
    static func parseRegistration(
        ocrText: String,
        aiService: any LocalAIServiceProviding,
        language: AppLanguage,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async -> ParsedRegistrationDocument? {
        let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let deterministic = RegistrationTextParser.parse(trimmed, referenceDate: referenceDate, calendar: calendar)
        var aiResult: ParsedRegistrationDocument?
        if aiService.availability() == .available {
            aiResult = try? await aiService.parseRegistrationDocument(ocrText: trimmed, language: language)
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
        guard aiService.availability() == .available else { return nil }
        let text = isPDF
            ? await DocumentTextExtractor.extractText(fromPDFData: data)
            : await DocumentTextExtractor.extractText(fromImageData: data)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? await aiService.parseInsuranceOrTaxDocument(
            ocrText: trimmed,
            kind: kind,
            language: language
        )
    }
}
