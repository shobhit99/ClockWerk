import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import os

actor VideoFrameSource: VideoFrameProviding {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "videoFrameSource")

    private let assetURL: URL

    init(assetURL: URL) {
        self.assetURL = assetURL
    }

    func frame(at time: CMTime) async throws -> CVPixelBuffer? {
        let asset = AVURLAsset(url: assetURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            Self.logger.error("no video tracks in \(self.assetURL.path, privacy: .public)")
            return nil
        }

        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false

        let reader = try AVAssetReader(asset: asset)
        let duration = try await asset.load(.duration)

        // Normalize the seek time to a high-resolution timescale (600). Caller may pass
        // CMTime.zero (timescale=1), which would make `CMTime(seconds: 0.5, preferredTimescale: 1)`
        // round to 0 and collapse the window — no frames returned.
        let stableTimescale: CMTimeScale = 600
        let stableTime = CMTimeConvertScale(time, timescale: stableTimescale, method: .roundHalfAwayFromZero)
        let windowHalfSecond = CMTime(seconds: 0.5, preferredTimescale: stableTimescale)
        let windowEnd = min(CMTimeAdd(stableTime, windowHalfSecond), duration)
        reader.timeRange = CMTimeRange(start: stableTime, end: windowEnd)

        guard reader.canAdd(output) else {
            Self.logger.error("reader cannot add output for \(self.assetURL.path, privacy: .public)")
            return nil
        }
        reader.add(output)
        guard reader.startReading() else {
            Self.logger.error("reader failed to start: \(String(describing: reader.error), privacy: .public)")
            return nil
        }

        guard let sample = output.copyNextSampleBuffer(),
              let pb = CMSampleBufferGetImageBuffer(sample) else {
            Self.logger.warning("no frame returned for time \(CMTimeGetSeconds(time))s (window \(CMTimeGetSeconds(stableTime))…\(CMTimeGetSeconds(windowEnd)))")
            return nil
        }
        return pb
    }
}
