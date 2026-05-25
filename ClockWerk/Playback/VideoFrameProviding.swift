import Foundation
import CoreMedia
import CoreVideo

protocol VideoFrameProviding: Actor {
    /// Return the closest-PTS video frame at or before the given time.
    /// Returns nil if no frame is available.
    func frame(at time: CMTime) async throws -> CVPixelBuffer?
}
