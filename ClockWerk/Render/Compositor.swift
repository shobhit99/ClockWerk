import Foundation
import Metal
import CoreMedia
import os

@MainActor
final class Compositor {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "compositor")

    let resources: RenderResources

    init(resources: RenderResources) {
        self.resources = resources
    }

    /// Render the canvas into the given Metal texture. Caller owns the texture's lifecycle.
    /// `synchronous: true` blocks the calling thread until the GPU finishes drawing —
    /// required by the export pipeline, which reads back the CVPixelBuffer that backs
    /// the texture immediately after this returns. The preview path passes `false` so
    /// the main thread isn't stalled every frame.
    func render(_ canvas: Canvas, time: CMTime, into target: any MTLTexture, synchronous: Bool = true) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        guard let commandBuffer = resources.commandQueue.makeCommandBuffer() else {
            Self.logger.error("makeCommandBuffer failed")
            return
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            Self.logger.error("makeRenderCommandEncoder failed")
            commandBuffer.commit()
            return
        }
        let viewport = CGSize(width: target.width, height: target.height)
        for node in canvas.nodes {
            node.encode(into: encoder, time: time, viewportSize: viewport, resources: resources)
        }
        encoder.endEncoding()
        commandBuffer.commit()
        if synchronous {
            commandBuffer.waitUntilCompleted()
        }
    }
}
