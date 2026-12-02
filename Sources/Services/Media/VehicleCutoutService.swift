import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// Typed errors emitted by `VehicleCutoutProviding` / `VehicleCutoutService`.
enum VehicleCutoutError: Error, Sendable, Equatable {
    case invalidImageData
    case noForegroundDetected
    case visionUnavailable(String)
    case renderingFailed
    case pngEncodingFailed
}

/// Protocol abstracting vehicle subject cutout generation so UI and tests can inject deterministic mocks.
protocol VehicleCutoutProviding: Sendable {
    func makeCutoutPNG(from imageData: Data, maxDimension: CGFloat) async throws -> Data
}

extension VehicleCutoutProviding {
    func makeCutoutPNG(from imageData: Data) async throws -> Data {
        try await makeCutoutPNG(from: imageData, maxDimension: 1024)
    }
}

/// On-device `Vision` + `CoreImage` vehicle foreground segmentation service.
/// Isolates the reusable `CIContext` and all non-`Sendable` Vision/CoreImage objects inside an actor.
actor VehicleCutoutService: VehicleCutoutProviding {
    static let shared = VehicleCutoutService()

    private let context = CIContext(options: [.useSoftwareRenderer: false])

    init() {}

    /// Normalizes a `CIImage` extent origin to `(0, 0)` and uniformly downscales its longest side
    /// to at most `maxDimension` with integral bounds to prevent sub-pixel edge artifacts.
    static func normalizeAndDownscale(_ image: CIImage, maxDimension: CGFloat) -> CIImage {
        guard !image.extent.isEmpty,
              !image.extent.isInfinite,
              image.extent.width > 0,
              image.extent.height > 0
        else {
            return image
        }

        var normalized = image
        if normalized.extent.origin != .zero {
            normalized = normalized.transformed(
                by: CGAffineTransform(
                    translationX: -normalized.extent.origin.x,
                    y: -normalized.extent.origin.y
                )
            )
        }

        let longestSide = max(normalized.extent.width, normalized.extent.height)
        if maxDimension > 0, longestSide > maxDimension {
            let scale = maxDimension / longestSide
            normalized = normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            if normalized.extent.origin != .zero {
                normalized = normalized.transformed(
                    by: CGAffineTransform(
                        translationX: -normalized.extent.origin.x,
                        y: -normalized.extent.origin.y
                    )
                )
            }
            let targetWidth = max(1, floor(normalized.extent.width))
            let targetHeight = max(1, floor(normalized.extent.height))
            normalized = normalized.cropped(
                to: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
            )
        }

        return normalized
    }

    /// Generates an RGBA8 transparent PNG cutting out the foreground subject from `imageData`.
    func makeCutoutPNG(from imageData: Data, maxDimension: CGFloat) async throws -> Data {
        guard !imageData.isEmpty,
              let decoded = CIImage(data: imageData, options: [.applyOrientationProperty: true]),
              !decoded.extent.isEmpty,
              !decoded.extent.isInfinite,
              decoded.extent.width > 0,
              decoded.extent.height > 0
        else {
            throw VehicleCutoutError.invalidImageData
        }

        let normalizedImage = Self.normalizeAndDownscale(decoded, maxDimension: maxDimension)

        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: normalizedImage, options: [:])

        do {
            try handler.perform([request])
        } catch {
            throw VehicleCutoutError.visionUnavailable(error.localizedDescription)
        }

        guard let observation = request.results?.first,
              !observation.allInstances.isEmpty
        else {
            throw VehicleCutoutError.noForegroundDetected
        }

        let maskBuffer: CVPixelBuffer
        do {
            maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
        } catch {
            throw VehicleCutoutError.visionUnavailable(error.localizedDescription)
        }

        let maskImage = CIImage(cvPixelBuffer: maskBuffer)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = normalizedImage
        blend.maskImage = maskImage
        blend.backgroundImage = CIImage.empty()

        guard let blended = blend.outputImage?.cropped(to: normalizedImage.extent) else {
            throw VehicleCutoutError.renderingFailed
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let pngData = context.pngRepresentation(
                  of: blended,
                  format: .RGBA8,
                  colorSpace: colorSpace,
                  options: [:]
              )
        else {
            throw VehicleCutoutError.pngEncodingFailed
        }

        return pngData
    }
}
