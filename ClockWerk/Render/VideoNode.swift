import Foundation
import Metal
import CoreMedia
import CoreVideo
import simd

@MainActor
final class VideoNode: RenderNode {

    /// Current frame to render. Mutable so callers can swap each tick without rebuilding the node.
    var frame: CVPixelBuffer?
    let padding: Double
    let cornerRadius: Double
    let shadow: ShadowStyle
    let sourceAspectRatio: Double
    let zoom: Double          // 1.0 = no zoom
    let focusPoint: CGPoint   // (0.5, 0.5) = video center
    let motionBlurVec: CGPoint // displacement in `local` sampling space over the exposure window

    private struct Uniforms {
        var viewportSize: SIMD2<Float>
        var videoRectOrigin: SIMD2<Float>
        var videoRectSize: SIMD2<Float>
        var cornerRadius: Float
        var shadowRadius: Float
        var shadowOpacity: Float
        var videoSamplingScale: Float
        var videoSamplingOffset: SIMD2<Float>
        var motionBlurVec: SIMD2<Float>
        var _pad0: Float = 0
        var _pad1: Float = 0
    }

    private static var pipeline: (any MTLRenderPipelineState)?

    init(
        frame: CVPixelBuffer?,
        padding: Double,
        cornerRadius: Double,
        shadow: ShadowStyle,
        sourceAspectRatio: Double,
        zoom: Double = 1.0,
        focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5),
        motionBlurVec: CGPoint = .zero
    ) {
        self.frame = frame
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.sourceAspectRatio = sourceAspectRatio
        self.zoom = zoom
        self.focusPoint = focusPoint
        self.motionBlurVec = motionBlurVec
    }

    func encode(into encoder: any MTLRenderCommandEncoder, time: CMTime, viewportSize: CGSize, resources: RenderResources) {
        guard let frame = frame else { return }
        guard let texture = resources.texture(from: frame) else { return }
        guard let pipe = Self.makePipelineIfNeeded(resources: resources) else { return }

        encoder.setRenderPipelineState(pipe)

        let padPx = padding * min(viewportSize.width, viewportSize.height)
        let availableWidth  = viewportSize.width - 2 * padPx
        let availableHeight = viewportSize.height - 2 * padPx

        let availAspect = availableWidth / availableHeight
        var w = availableWidth
        var h = availableHeight
        if sourceAspectRatio > availAspect {
            h = w / sourceAspectRatio
        } else {
            w = h * sourceAspectRatio
        }
        let originX = (viewportSize.width - w) / 2.0
        let originY = (viewportSize.height - h) / 2.0

        var u = Uniforms(
            viewportSize: .init(Float(viewportSize.width), Float(viewportSize.height)),
            videoRectOrigin: .init(Float(originX), Float(originY)),
            videoRectSize: .init(Float(w), Float(h)),
            cornerRadius: Float(cornerRadius),
            shadowRadius: Float(shadow.enabled ? shadow.radius : 0),
            shadowOpacity: Float(shadow.enabled ? shadow.opacity : 0),
            videoSamplingScale: Float(zoom),
            videoSamplingOffset: .init(Float(focusPoint.x), Float(focusPoint.y)),
            motionBlurVec: .init(Float(motionBlurVec.x), Float(motionBlurVec.y))
        )

        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(resources.defaultSampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private static func makePipelineIfNeeded(resources: RenderResources) -> (any MTLRenderPipelineState)? {
        if let p = pipeline { return p }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = resources.library.makeFunction(name: "fullscreen_vertex")
        desc.fragmentFunction = resources.library.makeFunction(name: "video_fragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        do {
            let p = try resources.device.makeRenderPipelineState(descriptor: desc)
            pipeline = p
            return p
        } catch {
            return nil
        }
    }
}
