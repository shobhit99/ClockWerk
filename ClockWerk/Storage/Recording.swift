import Foundation
import CoreMedia

struct Recording: Equatable, Sendable {
    let bundleURL: URL
    let metadata: Metadata
    let videoURL: URL
    let micAudioURL: URL?
    let systemAudioURL: URL?
    let cursorURL: URL
    let cursorEvents: [CursorEvent]

    /// Convenience: the recording's natural aspect ratio (width / height).
    var sourceAspectRatio: Double {
        guard metadata.video.height > 0 else { return 16.0 / 9.0 }
        return Double(metadata.video.width) / Double(metadata.video.height)
    }

    /// The recording's full duration as a CMTime.
    var duration: CMTime {
        CMTime(value: CMTimeValue(metadata.durationMs), timescale: 1000)
    }
}
