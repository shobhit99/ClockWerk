import Foundation
import CoreMedia
import CoreVideo

/// A decoded video sample plus the actual PTS the decoder returned. Callers that
/// render the buffer should use `pts` (not the requested time) so the rendering
/// transform — zoom, focus, motion blur — refers to the same instant as the image.
struct DecodedFrame: Sendable {
    let pixelBuffer: CVPixelBuffer
    let pts: CMTime
}

protocol VideoFrameProviding: Actor {
    /// Return the closest-PTS video frame at or before the given time.
    /// Returns nil if no frame is available.
    func frame(at time: CMTime) async throws -> DecodedFrame?
}
