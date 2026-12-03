import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UIKit
import Vision

/// Typed errors emitted by `InvoiceOCRProviding` / `InvoiceOCRService`.
enum InvoiceOCRError: Error, Sendable, Equatable {
    case invalidImageData
    case invalidPDFData
    case emptyDocument
    case noTextDetected
    case recognitionFailed(String)

    var localizationKey: String {
        switch self {
        case .invalidImageData:
            "ai.ocr.error.invalid_image"
        case .invalidPDFData:
            "ai.ocr.error.invalid_pdf"
        case .emptyDocument:
            "ai.ocr.error.empty_document"
        case .noTextDetected:
            "ai.ocr.error.no_text"
        case .recognitionFailed:
            "ai.ocr.error.recognition_failed"
        }
    }
}

/// Output produced by offline `Vision` / `PDFKit` invoice text extraction.
struct InvoiceOCRResult: Sendable, Hashable {
    let text: String
    let pageCount: Int
    let usedEmbeddedPDFText: Bool

    init(text: String, pageCount: Int, usedEmbeddedPDFText: Bool) {
        self.text = text
        self.pageCount = pageCount
        self.usedEmbeddedPDFText = usedEmbeddedPDFText
    }
}

/// Protocol abstracting offline invoice OCR and PDF thumbnail rendering for dependency injection and testing.
protocol InvoiceOCRProviding: Sendable {
    func recognizeText(fromImageData data: Data) async throws -> InvoiceOCRResult
    func recognizeText(fromPDFData data: Data, maxPages: Int) async throws -> InvoiceOCRResult
    func renderFirstPDFPageJPEG(fromPDFData data: Data, maxDimension: CGFloat) async throws -> Data
}

extension InvoiceOCRProviding {
    func recognizeText(fromPDFData data: Data) async throws -> InvoiceOCRResult {
        try await recognizeText(fromPDFData: data, maxPages: InvoiceOCRService.defaultMaxPDFPages)
    }

    func renderFirstPDFPageJPEG(fromPDFData data: Data) async throws -> Data {
        try await renderFirstPDFPageJPEG(fromPDFData: data, maxDimension: 1024)
    }
}

/// Offline bilingual (`it-IT`, `en-US`, `en-GB`) invoice OCR and PDF extraction service.
/// Isolates all non-`Sendable` Vision requests and handlers inside an actor under Swift 6 strict concurrency.
actor InvoiceOCRService: InvoiceOCRProviding {
    static let shared = InvoiceOCRService()
    static let defaultRecognitionLanguages = ["it-IT", "en-US", "en-GB"]
    static let defaultMaxImageDimension: CGFloat = 2048
    static let defaultMaxPDFPages = 5

    private static let minimumEmbeddedTextLength = 20

    init() {}

    /// Extracts text from raw image bytes using EXIF-aware downsampling capped at 2048px and `VNRecognizeTextRequest`.
    func recognizeText(fromImageData data: Data) async throws -> InvoiceOCRResult {
        guard !data.isEmpty else {
            throw InvoiceOCRError.emptyDocument
        }

        guard let cgImage = Self.decodeImageApplyingOrientation(
            from: data,
            maxDimension: Self.defaultMaxImageDimension
        ) else {
            throw InvoiceOCRError.invalidImageData
        }

        let recognizedText = try recognizeTextSync(in: cgImage)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !recognizedText.isEmpty else {
            throw InvoiceOCRError.noTextDetected
        }

        return InvoiceOCRResult(
            text: recognizedText,
            pageCount: 1,
            usedEmbeddedPDFText: false
        )
    }

    /// Extracts text from PDF bytes using embedded `PDFPage.string` fast path first, falling back to rasterized OCR.
    func recognizeText(fromPDFData data: Data, maxPages: Int) async throws -> InvoiceOCRResult {
        guard !data.isEmpty else {
            throw InvoiceOCRError.emptyDocument
        }

        guard let document = PDFDocument(data: data), document.pageCount > 0 else {
            throw InvoiceOCRError.invalidPDFData
        }

        let pageLimit = min(document.pageCount, max(1, maxPages))
        var pageTexts: [String] = []
        var usedEmbeddedCount = 0

        for index in 0..<pageLimit {
            guard let page = document.page(at: index) else {
                continue
            }

            let embedded = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if embedded.count >= Self.minimumEmbeddedTextLength {
                pageTexts.append(embedded)
                usedEmbeddedCount += 1
                continue
            }

            if let renderedImage = renderPageToImage(page, maxDimension: Self.defaultMaxImageDimension),
               let cgImage = renderedImage.cgImage {
                let recognized = try recognizeTextSync(in: cgImage)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !recognized.isEmpty {
                    pageTexts.append(recognized)
                } else if !embedded.isEmpty {
                    pageTexts.append(embedded)
                }
            } else if !embedded.isEmpty {
                pageTexts.append(embedded)
            }
        }

        let combined = pageTexts
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !combined.isEmpty else {
            throw InvoiceOCRError.noTextDetected
        }

        return InvoiceOCRResult(
            text: combined,
            pageCount: pageLimit,
            usedEmbeddedPDFText: usedEmbeddedCount > 0
        )
    }

    /// Renders the first page of a PDF document as an opaque white-backed JPEG preview capped at `maxDimension`.
    func renderFirstPDFPageJPEG(fromPDFData data: Data, maxDimension: CGFloat) async throws -> Data {
        guard !data.isEmpty else {
            throw InvoiceOCRError.emptyDocument
        }

        guard let document = PDFDocument(data: data),
              document.pageCount > 0,
              let firstPage = document.page(at: 0),
              let renderedImage = renderPageToImage(firstPage, maxDimension: max(1, maxDimension)),
              let jpegData = renderedImage.jpegData(compressionQuality: 0.85)
        else {
            throw InvoiceOCRError.invalidPDFData
        }

        return jpegData
    }

    // MARK: - Private Helpers

    private static func decodeImageApplyingOrientation(
        from data: Data,
        maxDimension: CGFloat
    ) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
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
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbnailOptions as CFDictionary
        ),
              cgImage.width > 0,
              cgImage.height > 0
        else {
            return nil
        }

        return cgImage
    }

    private func recognizeTextSync(in cgImage: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = Self.defaultRecognitionLanguages
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw InvoiceOCRError.recognitionFailed(error.localizedDescription)
        }

        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    private func renderPageToImage(_ page: PDFPage, maxDimension: CGFloat) -> UIImage? {
        let maxPixelDimension = floor(max(1, maxDimension))
        let mediaBox = page.bounds(for: .mediaBox)
        guard !mediaBox.isEmpty, mediaBox.width > 0, mediaBox.height > 0 else {
            return nil
        }

        let longestSide = max(mediaBox.width, mediaBox.height, 1.0)
        let scale = min(2.0, maxPixelDimension / longestSide)
        let renderSize = CGSize(
            width: min(maxPixelDimension, max(1, ceil(mediaBox.width * scale))),
            height: min(maxPixelDimension, max(1, ceil(mediaBox.height * scale)))
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: renderSize))

            let cgContext = ctx.cgContext
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: renderSize.height)
            cgContext.scaleBy(x: scale, y: -scale)
            cgContext.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
            page.draw(with: .mediaBox, to: cgContext)
            cgContext.restoreGState()
        }
    }
}
