import Foundation
import CoreMedia
import CoreVideo
@testable import ClockWerk

actor FakeVideoFrameProvider: VideoFrameProviding {
    var buffer: CVPixelBuffer?
    var lastRequestedTime: CMTime = .zero

    init(buffer: CVPixelBuffer? = nil) {
        self.buffer = buffer
    }

    func setBuffer(_ buffer: CVPixelBuffer?) {
        self.buffer = buffer
    }

    func frame(at time: CMTime) async throws -> DecodedFrame? {
        lastRequestedTime = time
        guard let buffer else { return nil }
        return DecodedFrame(pixelBuffer: buffer, pts: time)
    }

    /// Build a simple 256×144 BGRA pixel buffer filled with one color.
    static func makeColorBuffer(width: Int = 256, height: Int = 144, r: UInt8 = 0, g: UInt8 = 128, b: UInt8 = 255) -> CVPixelBuffer? {
        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:],
            kCVPixelBufferMetalCompatibilityKey: true
        ]
        var pb: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        guard status == kCVReturnSuccess, let buffer = pb else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * stride + x * 4
                base[i + 0] = b
                base[i + 1] = g
                base[i + 2] = r
                base[i + 3] = 255
            }
        }
        return buffer
    }
}
