import XCTest
import Metal
import CoreMedia
@testable import ClockWerk

@MainActor
final class CompositorIntegrationTests: XCTestCase {

    func test_solidBackground_rendersExpectedColor() throws {
        let resources = try RenderResources()
        let compositor = Compositor(resources: resources)

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 320, height: 180, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        guard let target = resources.device.makeTexture(descriptor: desc) else {
            return XCTFail("could not create texture")
        }

        // Build a Canvas with only a red BackgroundNode (no VideoNode, no CVPixelBuffer needed)
        let bg = BackgroundNode(style: .color(r: 1.0, g: 0.0, b: 0.0, a: 1.0), blur: 0)
        let canvas = Canvas(nodes: [bg])

        compositor.render(canvas, time: .zero, into: target)

        // Force a synchronous wait for GPU
        let cb = resources.commandQueue.makeCommandBuffer()!
        cb.commit()
        cb.waitUntilCompleted()

        // Read back center pixel
        var pixel = [UInt8](repeating: 0, count: 4)
        target.getBytes(
            &pixel,
            bytesPerRow: 320 * 4,
            from: MTLRegion(origin: MTLOrigin(x: 160, y: 90, z: 0), size: MTLSize(width: 1, height: 1, depth: 1)),
            mipmapLevel: 0
        )
        // BGRA — red should be channel 2
        XCTAssertGreaterThan(pixel[2], 240, "red channel should be near 255 at center, got \(pixel[2])")
        XCTAssertLessThan(pixel[1], 15, "green should be near 0, got \(pixel[1])")
        XCTAssertLessThan(pixel[0], 15, "blue should be near 0, got \(pixel[0])")
    }
}
