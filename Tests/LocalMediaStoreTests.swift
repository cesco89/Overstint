import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Overstint

@Suite("LocalMediaStore")
struct LocalMediaStoreTests {
    private static func makeIsolatedStore() -> (store: LocalMediaStore, directory: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverstintMediaTests-\(UUID().uuidString)", isDirectory: true)
        return (LocalMediaStore(baseDirectory: tempDir), tempDir)
    }

    private static func makeOpaqueJPEGData(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1.0
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.jpegData(withCompressionQuality: 0.9) { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private static func makeTransparentPNGData(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 1.0
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.pngData { context in
            UIColor.systemRed.withAlphaComponent(0.75).setFill()
            context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
    }

    @Test("Oversized opaque image downsamples to <= 1024px preserving aspect ratio as JPEG")
    func oversizedImageDownsamplingRoundtrip() async throws {
        let (store, tempDir) = Self.makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oversizedJPEG = Self.makeOpaqueJPEGData(width: 2048, height: 1536)
        let relativePath = try await store.saveImageData(oversizedJPEG)

        #expect(relativePath.hasPrefix("vehicles/"))
        #expect(relativePath.hasSuffix(".jpg"))
        let existsOnDisk = await store.exists(relativePath: relativePath)
        #expect(existsOnDisk)

        let loadedImage = await store.loadImage(relativePath: relativePath)
        let reloaded = try #require(loadedImage)
        #expect(reloaded.size.width == 1024)
        #expect(reloaded.size.height == 768)

        let cgImage = try #require(reloaded.cgImage)
        #expect(cgImage.width <= 1024)
        #expect(cgImage.height <= 1024)
        #expect(cgImage.width == 1024)
        #expect(cgImage.height == 768)
    }

    @Test("Transparent image persists as PNG and saveProcessedPNG preserves cutout bytes")
    func transparentPNGAndProcessedCutoutRoundtrip() async throws {
        let (store, tempDir) = Self.makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let transparentPNG = Self.makeTransparentPNGData(width: 400, height: 400)
        let savedPath = try await store.saveImageData(transparentPNG, preserveTransparency: true)

        #expect(savedPath.hasPrefix("vehicles/"))
        #expect(savedPath.hasSuffix(".png"))

        let loadedData = try await store.loadData(relativePath: savedPath)
        #expect(!loadedData.isEmpty)

        let loadedImage = await store.loadImage(relativePath: savedPath)
        let reloaded = try #require(loadedImage)
        let cgImage = try #require(reloaded.cgImage)
        #expect(cgImage.width == 400)
        #expect(cgImage.height == 400)
        let hasAlpha = switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast:
            true
        default:
            false
        }
        #expect(hasAlpha)

        let cutoutPath = try await store.saveProcessedPNG(transparentPNG)
        #expect(cutoutPath.hasPrefix("cutouts/"))
        #expect(cutoutPath.hasSuffix(".png"))
        let loadedCutoutData = try await store.loadData(relativePath: cutoutPath)
        #expect(loadedCutoutData == transparentPNG)
    }

    @Test("Delete removes file from disk and evicts cached UIImage variants")
    func deleteAndCacheEviction() async throws {
        let (store, tempDir) = Self.makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pngData = Self.makeTransparentPNGData(width: 512, height: 512)
        let relativePath = try await store.saveImageData(pngData, preserveTransparency: true)

        // Populate multiple cache keys for the same relative path.
        let fullCached = await store.loadImage(relativePath: relativePath)
        let thumbCached = await store.loadImage(relativePath: relativePath, maxPixelSize: 256)
        #expect(fullCached != nil)
        #expect(thumbCached != nil)

        try await store.delete(relativePath: relativePath)

        let existsAfterDelete = await store.exists(relativePath: relativePath)
        let fullAfterDelete = await store.loadImage(relativePath: relativePath)
        let thumbAfterDelete = await store.loadImage(relativePath: relativePath, maxPixelSize: 256)
        #expect(!existsAfterDelete)
        #expect(fullAfterDelete == nil)
        #expect(thumbAfterDelete == nil)

        await #expect(throws: LocalMediaStoreError.fileNotFound) {
            _ = try await store.loadData(relativePath: relativePath)
        }
    }

    @Test("Path traversal and absolute paths are rejected with invalidRelativePath")
    func pathTraversalRejection() async throws {
        let (store, tempDir) = Self.makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let invalidPaths = [
            "",
            "../escape.png",
            "vehicles/../../escape.png",
            "/absolute/path.png",
            "vehicles//double-slash.png"
        ]

        for invalidPath in invalidPaths {
            await #expect(throws: LocalMediaStoreError.invalidRelativePath) {
                _ = try await store.fileURL(for: invalidPath)
            }
            await #expect(throws: LocalMediaStoreError.invalidRelativePath) {
                _ = try await store.loadData(relativePath: invalidPath)
            }
            await #expect(throws: LocalMediaStoreError.invalidRelativePath) {
                try await store.delete(relativePath: invalidPath)
            }
            let invalidExists = await store.exists(relativePath: invalidPath)
            let invalidLoadedImage = await store.loadImage(relativePath: invalidPath)
            #expect(!invalidExists)
            #expect(invalidLoadedImage == nil)
        }
    }
}
