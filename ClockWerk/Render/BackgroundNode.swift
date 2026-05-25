import Foundation
import Metal
import CoreMedia
import simd

@MainActor
final class BackgroundNode: RenderNode {

    let style: BackgroundStyle
    let blur: Double  // 0...1, unused in v1 (deferred)

    private struct Uniforms {
        var color0: SIMD4<Float>
        var color1: SIMD4<Float>
        var angle: Float
        var mode: Int32  // 0=solid, 1=gradient, 2=texture
    }

    private static var pipeline: (any MTLRenderPipelineState)?

    init(style: BackgroundStyle, blur: Double) {
        self.style = style
        self.blur = blur
    }

    func encode(into encoder: any MTLRenderCommandEncoder, time: CMTime, viewportSize: CGSize, resources: RenderResources) {
        guard let pipe = Self.makePipelineIfNeeded(resources: resources) else { return }
        encoder.setRenderPipelineState(pipe)

        var uniforms = uniformsForStyle()
        var texture: (any MTLTexture)? = nil

        switch style {
        case .wallpaper(let id):
            if let wp = BackgroundLibrary.wallpaper(by: id) {
                texture = resources.wallpaperTexture(named: wp.assetCatalogName)
            }
        case .image(let bookmarkData):
            if let tex = Self.loadImageFromBookmark(bookmarkData, resources: resources) {
                texture = tex
            }
        default:
            break
        }

        // If we wanted texture mode but failed to load, fall back to solid black.
        if uniforms.mode == 2 && texture == nil {
            uniforms.mode = 0
            uniforms.color0 = .init(0, 0, 0, 1)
        }

        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        if let tex = texture {
            encoder.setFragmentTexture(tex, index: 0)
        }
        encoder.setFragmentSamplerState(resources.defaultSampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func uniformsForStyle() -> Uniforms {
        switch style {
        case .color(let r, let g, let b, let a):
            return Uniforms(
                color0: .init(Float(r), Float(g), Float(b), Float(a)),
                color1: .zero,
                angle: 0, mode: 0
            )
        case .gradient(let id):
            let g = BackgroundLibrary.gradient(by: id) ?? BackgroundLibrary.gradients[0]
            let s0 = g.stops.first!.color
            let s1 = g.stops.last!.color
            return Uniforms(
                color0: .init(Float(s0.r), Float(s0.g), Float(s0.b), Float(s0.a)),
                color1: .init(Float(s1.r), Float(s1.g), Float(s1.b), Float(s1.a)),
                angle: Float(g.angleDegrees * .pi / 180),
                mode: 1
            )
        case .wallpaper, .image:
            return Uniforms(
                color0: .init(0, 0, 0, 1),
                color1: .zero,
                angle: 0, mode: 2
            )
        case .none:
            return Uniforms(
                color0: .init(0, 0, 0, 1),
                color1: .zero,
                angle: 0, mode: 0
            )
        }
    }

    private static func makePipelineIfNeeded(resources: RenderResources) -> (any MTLRenderPipelineState)? {
        if let p = pipeline { return p }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = resources.library.makeFunction(name: "fullscreen_vertex")
        desc.fragmentFunction = resources.library.makeFunction(name: "background_fragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = false
        do {
            let p = try resources.device.makeRenderPipelineState(descriptor: desc)
            pipeline = p
            return p
        } catch {
            return nil
        }
    }

    private static func loadImageFromBookmark(_ data: Data, resources: RenderResources) -> (any MTLTexture)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], bookmarkDataIsStale: &stale) else {
            return nil
        }
        _ = url.startAccessingSecurityScopedResource()
        defer { url.stopAccessingSecurityScopedResource() }
        return try? resources.textureLoader.newTexture(URL: url, options: [.SRGB: false])
    }
}
