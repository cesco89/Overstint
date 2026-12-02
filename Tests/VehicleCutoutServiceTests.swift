import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import Overstint

@Suite("VehicleCutoutService")
struct VehicleCutoutServiceTests {
    private struct MockVehicleCutoutProvider: VehicleCutoutProviding {
        enum Mode: Sendable {
            case success(Data)
            case failure(VehicleCutoutError)
        }

        let mode: Mode

        func makeCutoutPNG(from imageData: Data, maxDimension: CGFloat) async throws -> Data {
            switch mode {
            case let .success(pngData):
                return pngData
            case let .failure(error):
                throw error
            }
        }
    }

    @Test("Invalid or empty image data throws VehicleCutoutError.invalidImageData")
    func invalidImageDataThrowsTypedError() async {
        let service = VehicleCutoutService()

        await #expect(throws: VehicleCutoutError.invalidImageData) {
            _ = try await service.makeCutoutPNG(from: Data())
        }

        await #expect(throws: VehicleCutoutError.invalidImageData) {
            _ = try await service.makeCutoutPNG(from: Data("not-valid-image-bytes".utf8))
        }
    }

    @Test("normalizeAndDownscale shifts non-zero origin to (0,0) and caps longest side to 1024")
    func normalizeAndDownscaleShiftsOriginAndCapsDimensions() {
        let offsetImage = CIImage(color: .red)
            .cropped(to: CGRect(x: 50, y: -30, width: 2400, height: 1200))

        let normalized = VehicleCutoutService.normalizeAndDownscale(offsetImage, maxDimension: 1024)
        #expect(normalized.extent.origin == .zero)
        #expect(normalized.extent.width == 1024)
        #expect(normalized.extent.height == 512)

        let smallOffsetImage = CIImage(color: .blue)
            .cropped(to: CGRect(x: 15, y: 25, width: 800, height: 600))
        let normalizedSmall = VehicleCutoutService.normalizeAndDownscale(smallOffsetImage, maxDimension: 1024)
        #expect(normalizedSmall.extent.origin == .zero)
        #expect(normalizedSmall.extent.width == 800)
        #expect(normalizedSmall.extent.height == 600)

        let empty = VehicleCutoutService.normalizeAndDownscale(CIImage.empty(), maxDimension: 1024)
        #expect(empty.extent.isEmpty)
    }

    @Test("VehicleCutoutProviding supports deterministic mock passthrough and visionUnavailable fallback")
    func protocolMockSupportsPassthroughAndSimulatorFallback() async throws {
        let expectedPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let successProvider: any VehicleCutoutProviding = MockVehicleCutoutProvider(
            mode: .success(expectedPNG)
        )

        let output = try await successProvider.makeCutoutPNG(from: Data("raw-photo".utf8))
        #expect(output == expectedPNG)

        let unavailableProvider: any VehicleCutoutProviding = MockVehicleCutoutProvider(
            mode: .failure(.visionUnavailable("Could not create inference context"))
        )

        await #expect(
            throws: VehicleCutoutError.visionUnavailable("Could not create inference context")
        ) {
            _ = try await unavailableProvider.makeCutoutPNG(from: Data("raw-photo".utf8))
        }
    }
}
