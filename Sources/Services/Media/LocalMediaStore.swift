import CoreGraphics
import Foundation
import ImageIO
import UIKit

/// Errors surfaced by `LocalMediaStore` during path validation, decoding, encoding, or file I/O.
enum LocalMediaStoreError: Error, Sendable, Equatable {
    case invalidRelativePath
    case invalidImageData
    case encodingFailed
    case fileNotFound
}

/// Actor-isolated local media persistence and off-main-actor image decoding cache.
/// All persisted references returned to callers are relative to `Application Support/OverstintMedia/`.
actor LocalMediaStore {
    static let shared = LocalMediaStore()

    private let baseDirectory: URL
    private let imageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()
    private var trackedCacheKeys: [String: Set<String>] = [:]

    init() {
        self.baseDirectory = Self.defaultBaseDirectory()
    }

    init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
    }

    /// Downsamples raw image data to at most `maxPixelSize` on its longest side (baking EXIF orientation),
    /// writes it atomically under `subdirectory`, and returns the relative path.
    @discardableResult
    func saveImageData(
        _ data: Data,
        subdirectory: String = "vehicles",
        fileName: String? = nil,
        maxPixelSize: CGFloat = 1024,
        preserveTransparency: Bool? = nil
    ) throws -> String {
        guard !data.isEmpty else {
            throw LocalMediaStoreError.invalidImageData
        }

        let effectiveMaxPixelSize = max(1, maxPixelSize)
        guard let cgImage = Self.downsampleImage(data: data, maxPixelSize: effectiveMaxPixelSize) else {
            throw LocalMediaStoreError.invalidImageData
        }

        let hasAlpha = Self.hasAlphaChannel(cgImage)
        let shouldPreserveTransparency = preserveTransparency ?? hasAlpha
        let fileExtension = shouldPreserveTransparency ? "png" : "jpg"

        let uiImage = UIImage(cgImage: cgImage)
        let encodedData: Data? = if shouldPreserveTransparency {
            uiImage.pngData()
        } else {
            uiImage.jpegData(compressionQuality: 0.85)
        }

        guard let encodedData else {
            throw LocalMediaStoreError.encodingFailed
        }

        let relativePath = try buildRelativePath(
            subdirectory: subdirectory,
            fileName: fileName,
            requiredExtension: fileExtension
        )
        try writeAtomically(encodedData, toRelativePath: relativePath)
        return relativePath
    }

    /// Persists already-processed PNG bytes (for example from `VehicleCutoutService`) without re-encoding.
    @discardableResult
    func saveProcessedPNG(
        _ pngData: Data,
        subdirectory: String = "cutouts",
        fileName: String? = nil
    ) throws -> String {
        guard !pngData.isEmpty,
              let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              CGImageSourceGetCount(source) > 0
        else {
            throw LocalMediaStoreError.invalidImageData
        }

        let relativePath = try buildRelativePath(
            subdirectory: subdirectory,
            fileName: fileName,
            requiredExtension: "png"
        )
        try writeAtomically(pngData, toRelativePath: relativePath)
        return relativePath
    }

    /// Persists raw file bytes at the validated `relativePath` without re-encoding image data.
    func saveRawData(_ data: Data, relativePath: String) throws {
        try writeAtomically(data, toRelativePath: relativePath)
    }

    /// Persists a PDF or image document under `documents/` and returns its relative path.
    @discardableResult
    func saveDocumentData(
        _ data: Data,
        fileExtension: String,
        subdirectory: String = "documents",
        fileName: String? = nil
    ) throws -> String {
        guard !data.isEmpty else {
            throw LocalMediaStoreError.invalidImageData
        }
        let cleanedExt = fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .lowercased()
        let allowed = Set(["pdf", "jpg", "jpeg", "png"])
        let resolvedExt = allowed.contains(cleanedExt) ? cleanedExt : "pdf"
        let relativePath = try buildRelativePath(
            subdirectory: subdirectory,
            fileName: fileName,
            requiredExtension: resolvedExt
        )
        try writeAtomically(data, toRelativePath: relativePath)
        return relativePath
    }

    /// Loads raw file bytes for a validated relative path.
    func loadData(relativePath: String) throws -> Data {
        let url = try fileURL(for: relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LocalMediaStoreError.fileNotFound
        }
        return try Data(contentsOf: url)
    }

    /// Loads, optionally downsamples, and pre-decodes a `UIImage` off `@MainActor` with `NSCache` caching.
    func loadImage(relativePath: String, maxPixelSize: CGFloat? = nil) -> UIImage? {
        guard let normalizedPath = try? normalizeRelativePath(relativePath),
              let url = try? resolvedURL(forNormalizedRelativePath: normalizedPath)
        else {
            return nil
        }

        let sanitizedMaxPixel: CGFloat? = if let maxPixelSize, maxPixelSize > 0 {
            maxPixelSize
        } else {
            nil
        }
        let sizeSuffix = sanitizedMaxPixel.map { Int($0.rounded()) } ?? 0
        let cacheKey = "\(normalizedPath)#\(sizeSuffix)"

        if let cached = imageCache.object(forKey: cacheKey as NSString) {
            return cached
        }

        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url)
        else {
            return nil
        }

        let decodedImage: UIImage? = if let sanitizedMaxPixel {
            Self.downsampleImage(data: data, maxPixelSize: sanitizedMaxPixel).map { UIImage(cgImage: $0) }
        } else {
            UIImage(data: data)
        }

        guard let decodedImage else {
            return nil
        }

        let prepared = decodedImage.preparingForDisplay() ?? decodedImage
        let cost = Self.estimatedByteCost(for: prepared)
        imageCache.setObject(prepared, forKey: cacheKey as NSString, cost: cost)
        trackedCacheKeys[normalizedPath, default: []].insert(cacheKey)
        return prepared
    }

    /// Deletes the media file if present and evicts all cached variants associated with `relativePath`.
    func delete(relativePath: String) throws {
        let normalizedPath = try normalizeRelativePath(relativePath)
        let url = try resolvedURL(forNormalizedRelativePath: normalizedPath)

        evictCache(forNormalizedRelativePath: normalizedPath)

        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Returns all persisted relative file paths inside `baseDirectory`, sorted deterministically.
    func listAllRelativePaths() throws -> [String] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: baseDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            return []
        }

        let baseResolved = baseDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let basePrefix = baseResolved.path.hasSuffix("/")
            ? baseResolved.path
            : baseResolved.path + "/"

        guard let enumerator = FileManager.default.enumerator(
            at: baseResolved,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var relativePaths: [String] = []
        while let item = enumerator.nextObject() as? URL {
            let values = try item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values.isDirectory == true {
                continue
            }
            if let isRegularFile = values.isRegularFile, !isRegularFile {
                continue
            }
            if item.lastPathComponent.hasPrefix(".") {
                continue
            }

            let itemResolved = item.standardizedFileURL.resolvingSymlinksInPath()
            guard itemResolved.path.hasPrefix(basePrefix) else {
                continue
            }

            let rawRelative = String(itemResolved.path.dropFirst(basePrefix.count))
            let normalized = try normalizeRelativePath(rawRelative)
            relativePaths.append(normalized)
        }

        return relativePaths.sorted()
    }

    /// Removes all persisted media files inside `baseDirectory` and evicts all cached images.
    func removeAll() throws {
        imageCache.removeAllObjects()
        trackedCacheKeys.removeAll()

        guard FileManager.default.fileExists(atPath: baseDirectory.path) else {
            return
        }

        let items = try FileManager.default.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: nil,
            options: []
        )
        for item in items {
            try FileManager.default.removeItem(at: item)
        }
    }

    /// Returns whether a file exists at the given validated relative path.
    func exists(relativePath: String) -> Bool {
        guard let url = try? fileURL(for: relativePath) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Validates and resolves a relative media path to a sandboxed file `URL`.
    func fileURL(for relativePath: String) throws -> URL {
        let normalizedPath = try normalizeRelativePath(relativePath)
        return try resolvedURL(forNormalizedRelativePath: normalizedPath)
    }

    // MARK: - Private Helpers

    private static func defaultBaseDirectory() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL.applicationSupportDirectory
        return appSupport.appendingPathComponent("OverstintMedia", isDirectory: true)
    }

    private func writeAtomically(_ data: Data, toRelativePath relativePath: String) throws {
        let normalizedPath = try normalizeRelativePath(relativePath)
        let destinationURL = try resolvedURL(forNormalizedRelativePath: normalizedPath)
        let directoryURL = destinationURL.deletingLastPathComponent()

        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        evictCache(forNormalizedRelativePath: normalizedPath)
        try data.write(to: destinationURL, options: .atomic)
    }

    private func evictCache(forNormalizedRelativePath normalizedPath: String) {
        guard let keys = trackedCacheKeys.removeValue(forKey: normalizedPath) else {
            return
        }
        for key in keys {
            imageCache.removeObject(forKey: key as NSString)
        }
    }

    private func buildRelativePath(
        subdirectory: String,
        fileName: String?,
        requiredExtension: String
    ) throws -> String {
        let cleanSubdirectory: String
        if subdirectory.isEmpty {
            cleanSubdirectory = ""
        } else {
            cleanSubdirectory = try normalizeRelativePath(subdirectory)
        }

        let resolvedFileName: String
        if let fileName {
            guard !fileName.isEmpty,
                  !fileName.contains("/"),
                  !fileName.contains("\\"),
                  !fileName.contains("\0"),
                  fileName != ".",
                  fileName != ".."
            else {
                throw LocalMediaStoreError.invalidRelativePath
            }
            resolvedFileName = Self.applyingExtension(requiredExtension, to: fileName)
        } else {
            resolvedFileName = "\(UUID().uuidString).\(requiredExtension)"
        }

        let combined = cleanSubdirectory.isEmpty
            ? resolvedFileName
            : "\(cleanSubdirectory)/\(resolvedFileName)"
        return try normalizeRelativePath(combined)
    }

    private static func applyingExtension(_ requiredExtension: String, to fileName: String) -> String {
        let lowercased = fileName.lowercased()
        let knownImageExtensions = [".png", ".jpg", ".jpeg", ".heic", ".webp"]
        if lowercased.hasSuffix(".\(requiredExtension.lowercased())") {
            return fileName
        }
        for ext in knownImageExtensions where lowercased.hasSuffix(ext) {
            let prefixLength = fileName.count - ext.count
            return "\(fileName.prefix(prefixLength)).\(requiredExtension)"
        }
        return "\(fileName).\(requiredExtension)"
    }

    private func normalizeRelativePath(_ relativePath: String) throws -> String {
        guard !relativePath.isEmpty,
              !relativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.contains("\\"),
              !relativePath.contains("\0")
        else {
            throw LocalMediaStoreError.invalidRelativePath
        }

        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty else {
            throw LocalMediaStoreError.invalidRelativePath
        }

        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                throw LocalMediaStoreError.invalidRelativePath
            }
        }

        return components.map(String.init).joined(separator: "/")
    }

    private func resolvedURL(forNormalizedRelativePath normalizedPath: String) throws -> URL {
        let baseStandardized = baseDirectory.standardizedFileURL
        let candidateURL = baseStandardized.appendingPathComponent(normalizedPath, isDirectory: false).standardizedFileURL
        let basePrefix = baseStandardized.path.hasSuffix("/")
            ? baseStandardized.path
            : baseStandardized.path + "/"

        guard candidateURL.path.hasPrefix(basePrefix) else {
            throw LocalMediaStoreError.invalidRelativePath
        }
        return candidateURL
    }

    private static func downsampleImage(data: Data, maxPixelSize: CGFloat) -> CGImage? {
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
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }

    private static func hasAlphaChannel(_ cgImage: CGImage) -> Bool {
        switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast:
            true
        default:
            false
        }
    }

    private static func estimatedByteCost(for image: UIImage) -> Int {
        if let cgImage = image.cgImage {
            return max(1, cgImage.bytesPerRow * cgImage.height)
        }
        let pixelWidth = max(1, Int(image.size.width * image.scale))
        let pixelHeight = max(1, Int(image.size.height * image.scale))
        return max(1, pixelWidth * pixelHeight * 4)
    }
}
