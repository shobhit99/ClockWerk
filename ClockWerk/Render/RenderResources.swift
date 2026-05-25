import Foundation
import Metal
import MetalKit
import CoreVideo
import AppKit
import os

@MainActor
final class RenderResources {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "renderResources")

    let device: any MTLDevice
    let commandQueue: any MTLCommandQueue
    let library: any MTLLibrary
    let textureLoader: MTKTextureLoader
    let textureCache: CVMetalTextureCache
    let defaultSampler: any MTLSamplerState

    private var wallpaperTextures: [String: any MTLTexture] = [:]

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw RenderResourcesError.noMetalDevice
        }
        self.device = device

        guard let queue = device.makeCommandQueue() else {
            throw RenderResourcesError.noCommandQueue
        }
        self.commandQueue = queue

        // The shader library is built from Shaders.metal in the app bundle.
        do {
            self.library = try device.makeDefaultLibrary(bundle: .main)
        } catch {
            throw RenderResourcesError.noShaderLibrary(error)
        }

        self.textureLoader = MTKTextureLoader(device: device)

        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard status == kCVReturnSuccess, let cache = cache else {
            throw RenderResourcesError.textureCacheFailed
        }
        self.textureCache = cache

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else {
            throw RenderResourcesError.samplerFailed
        }
        self.defaultSampler = sampler
    }

    /// Loads (and caches) a wallpaper texture by its asset-catalog name.
    func wallpaperTexture(named name: String) -> (any MTLTexture)? {
        if let cached = wallpaperTextures[name] { return cached }
        guard let image = NSImage(named: name),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Self.logger.error("wallpaper not found: \(name, privacy: .public)")
            return nil
        }
        do {
            let tex = try textureLoader.newTexture(cgImage: cg, options: [
                .SRGB: false,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
            ])
            wallpaperTextures[name] = tex
            return tex
        } catch {
            Self.logger.error("texture load failed for \(name, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Bridge a CVPixelBuffer to a MTLTexture via the texture cache.
    func texture(from pixelBuffer: CVPixelBuffer) -> (any MTLTexture)? {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, pixelBuffer, nil,
            .bgra8Unorm, width, height, 0, &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex = cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }
}

enum RenderResourcesError: Error {
    case noMetalDevice
    case noCommandQueue
    case noShaderLibrary(Error)
    case textureCacheFailed
    case samplerFailed
}
