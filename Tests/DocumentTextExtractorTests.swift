import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Overstint

@Suite("DocumentTextExtractor")
struct DocumentTextExtractorTests {
    private static func box(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 0.2, height: CGFloat = 0.02) -> OCRTextBox {
        OCRTextBox(text: text, boundingBox: CGRect(x: x, y: y, width: width, height: height))
    }

    /// JPEG of `width` x `height` pixels stored with the given EXIF orientation (6 = rotate 90 degrees).
    private static func makeJPEG(width: Int, height: Int, orientation: Int) -> Data? {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let properties: [CFString: Any] = [kCGImagePropertyOrientation: orientation]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    @Test("Observations on the same visual row join left to right; rows go top to bottom")
    func orderedLinesGroupsRows() {
        let boxes = [
            Self.box("343,63", x: 0.55, y: 0.701),
            Self.box("Polizza n°:", x: 0.10, y: 0.800),
            Self.box("1234567890", x: 0.40, y: 0.802),
            Self.box("Premio dovuto alla firma:", x: 0.10, y: 0.700, width: 0.4)
        ]
        #expect(DocumentTextExtractor.orderedLines(boxes) == [
            "Polizza n°:  1234567890",
            "Premio dovuto alla firma:  343,63"
        ])
    }

    @Test("Rows farther apart than half a line stay separate; blank observations are dropped")
    func orderedLinesKeepsSeparateRows() {
        let boxes = [
            Self.box("TESTCITTA, 19/03/2026", x: 0.10, y: 0.85, width: 0.3),
            Self.box("   ", x: 0.10, y: 0.90),
            Self.box("RICEVUTA", x: 0.40, y: 0.90)
        ]
        #expect(DocumentTextExtractor.orderedLines(boxes) == ["RICEVUTA", "TESTCITTA, 19/03/2026"])
        #expect(DocumentTextExtractor.orderedLines([]).isEmpty)
    }

    @Test("Photos are decoded upright using their EXIF orientation")
    func decodeAppliesOrientation() throws {
        let data = try #require(Self.makeJPEG(width: 40, height: 20, orientation: 6))
        let image = try #require(DocumentTextExtractor.decodeOrientedImage(from: data))
        #expect(image.width == 20)
        #expect(image.height == 40)
    }

    @Test("Unreadable image data decodes to nil and extracts no text")
    func decodeRejectsCorruptData() async {
        let corrupt = Data("not-an-image".utf8)
        #expect(DocumentTextExtractor.decodeOrientedImage(from: corrupt) == nil)
        let text = await DocumentTextExtractor.extractText(fromImageData: corrupt)
        #expect(text.isEmpty)
    }
}
