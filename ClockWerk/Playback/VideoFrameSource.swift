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
        guard let videoTrack = videoTracks.first else { return nil }

        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false

        let reader = try AVAssetReader(asset: asset)
        // Snap to a small window starting at `time`; one frame should fall in it.
        let duration = try await asset.load(.duration)
        let windowEnd = min(CMTimeAdd(time, CMTime(seconds: 0.5, preferredTimescale: time.timescale)), duration)
        reader.timeRange = CMTimeRange(start: time, end: windowEnd)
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
            return nil
        }
        return pb
    }
}
