import CoreGraphics
import Foundation
import PDFKit
import Testing
import UIKit
@testable import Overstint

@Suite("InvoiceOCRService")
struct InvoiceOCRServiceTests {
    private static func makeSamplePDFData(pages: [String]) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        return renderer.pdfData { context in
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineBreakMode = .byWordWrapping

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 16),
                .foregroundColor: UIColor.black,
                .paragraphStyle: paragraphStyle
            ]

            for pageText in pages {
                context.beginPage()
                UIColor.white.setFill()
                context.fill(pageRect)

                let textRect = pageRect.insetBy(dx: 48, dy: 48)
                NSAttributedString(string: pageText, attributes: attributes).draw(in: textRect)
            }
        }
    }

    @Test("Empty and corrupt inputs throw typed InvoiceOCRError cases")
    func emptyAndCorruptInputsThrowTypedErrors() async {
        let service = InvoiceOCRService()
        let corruptImageData = Data("not-an-image".utf8)
        let corruptPDFData = Data("not-a-pdf".utf8)

        await #expect(throws: InvoiceOCRError.emptyDocument) {
            _ = try await service.recognizeText(fromImageData: Data())
        }

        await #expect(throws: InvoiceOCRError.invalidImageData) {
            _ = try await service.recognizeText(fromImageData: corruptImageData)
        }

        await #expect(throws: InvoiceOCRError.emptyDocument) {
            _ = try await service.recognizeText(fromPDFData: Data())
        }

        await #expect(throws: InvoiceOCRError.invalidPDFData) {
            _ = try await service.recognizeText(fromPDFData: corruptPDFData)
        }

        await #expect(throws: InvoiceOCRError.emptyDocument) {
            _ = try await service.renderFirstPDFPageJPEG(fromPDFData: Data())
        }

        await #expect(throws: InvoiceOCRError.invalidPDFData) {
            _ = try await service.renderFirstPDFPageJPEG(fromPDFData: corruptPDFData)
        }
    }

    @Test("Embedded PDF text fast path extracts bilingual Italian and English invoice text")
    func embeddedPDFTextFastPathExtractsBilingualInvoice() async throws {
        let pages = [
            "Officina Rossa Srl - Fattura #2026-041 - Tagliando 24.500 km - Totale EUR 340.00",
            "Brake Fluid Replacement - Motul RBF 600 - Labor 1.5h - Parts EUR 45.00"
        ]
        let pdfData = Self.makeSamplePDFData(pages: pages)
        let service = InvoiceOCRService()

        let result = try await service.recognizeText(fromPDFData: pdfData)

        #expect(result.usedEmbeddedPDFText == true)
        #expect(result.pageCount == 2)
        #expect(result.text.contains("Officina Rossa"))
        #expect(result.text.contains("340.00"))
        #expect(result.text.contains("Motul RBF 600"))
    }

    @Test("PDF extraction caps processed pages at maxPages")
    func pdfExtractionCapsProcessedPagesAtMaxPages() async throws {
        let pages = (1...7).map { index in
            "Overstint Invoice Page Marker \(index) - Maintenance Item \(index) - Total EUR \(index)0.00"
        }
        let pdfData = Self.makeSamplePDFData(pages: pages)
        let service = InvoiceOCRService()

        let result = try await service.recognizeText(fromPDFData: pdfData, maxPages: 5)

        #expect(result.usedEmbeddedPDFText == true)
        #expect(result.pageCount == 5)
        #expect(result.text.contains("Page Marker 1"))
        #expect(result.text.contains("Page Marker 5"))
        #expect(!result.text.contains("Page Marker 6"))
        #expect(!result.text.contains("Page Marker 7"))

        let defaultCapResult = try await service.recognizeText(fromPDFData: pdfData)
        #expect(defaultCapResult.pageCount == 5)
    }

    @Test("renderFirstPDFPageJPEG outputs valid JPEG bounded by maxDimension")
    func renderFirstPDFPageJPEGProducesBoundedJPEGImage() async throws {
        let pages = [
            "Officina Rossa Srl - Fattura #2026-041 - Tagliando 24.500 km - Totale EUR 340.00",
            "Second page should not alter first page thumbnail output"
        ]
        let pdfData = Self.makeSamplePDFData(pages: pages)
        let service = InvoiceOCRService()

        let jpegData = try await service.renderFirstPDFPageJPEG(fromPDFData: pdfData, maxDimension: 512)
        #expect(!jpegData.isEmpty)

        let jpegSignature: [UInt8] = [0xFF, 0xD8]
        let hasJPEGSignature = jpegData.starts(with: jpegSignature)
        #expect(hasJPEGSignature)

        let renderedImage = try #require(UIImage(data: jpegData))
        let cgImage = try #require(renderedImage.cgImage)
        let longestPixelDimension = max(cgImage.width, cgImage.height)
        #expect(longestPixelDimension > 0)
        #expect(longestPixelDimension <= 512)
    }

    @Test("InvoiceOCRError localization keys are distinct, non-empty, and match bilingual recognition defaults")
    func errorLocalizationKeysAndDefaults() {
        let errors: [InvoiceOCRError] = [
            .invalidImageData,
            .invalidPDFData,
            .emptyDocument,
            .noTextDetected,
            .recognitionFailed("Vision timeout")
        ]

        let keys = errors.map { $0.localizationKey }
        let allNonEmpty = keys.allSatisfy { key in
            !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        #expect(allNonEmpty)
        #expect(Set(keys).count == errors.count)

        let expectedLanguages = ["it-IT", "en-US", "en-GB"]
        let configuredLanguages = InvoiceOCRService.defaultRecognitionLanguages
        #expect(configuredLanguages == expectedLanguages)
    }
}
