import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import os

actor VideoFrameSource: VideoFrameProviding {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "videoFrameSource")

    private let assetURL: URL

    // Open reader state — kept alive across calls during sequential forward playback.
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var asset: AVURLAsset?
    private var assetDuration: CMTime = .invalid
    private var videoTrack: AVAssetTrack?

    // Tracking the last frame we delivered so we can:
    //   • detect backward seeks / large jumps
    //   • return a stable image at the end of the clip or during rebuild
    // Optional<CMTime> instead of a .invalid sentinel keeps the logic clean.
    private var lastDeliveredPTS: CMTime?
    private var lastDeliveredFrame: CVPixelBuffer?

    /// Advance the reader if the jump is ≤ this many seconds forward.
    private let seekThresholdSeconds: Double = 0.5

    init(assetURL: URL) {
        self.assetURL = assetURL
    }

    // MARK: - VideoFrameProviding

    func frame(at time: CMTime) async throws -> CVPixelBuffer? {
        // Normalize to a high-resolution timescale so CMTime arithmetic is stable.
        // CMTime.zero has timescale 1; without conversion sub-second values collapse.
        let stableTimescale: CMTimeScale = 600
        let stableTime = CMTimeConvertScale(time, timescale: stableTimescale, method: .roundHalfAwayFromZero)

        // If the clip has been loaded before, guard against seeking past the end.
        if let dur = optionalValid(assetDuration), stableTime >= dur {
            return lastDeliveredFrame
        }

        // Decide: advance the open reader, or tear down and rebuild?
        if let currentReader = reader, let currentOutput = output, let lastPTS = lastDeliveredPTS {
            let delta = CMTimeGetSeconds(CMTimeSubtract(stableTime, lastPTS))

            if delta < 0 {
                // Backward seek — must rebuild.
                Self.logger.debug("backward seek Δ=\(delta, format: .fixed(precision: 3))s; rebuilding reader")
                return try await rebuildAndRead(at: stableTime)
            }
            if delta > seekThresholdSeconds {
                // Large forward jump — cheaper to seek than to drain many frames.
                Self.logger.debug("large forward jump Δ=\(delta, format: .fixed(precision: 3))s; rebuilding reader")
                return try await rebuildAndRead(at: stableTime)
            }
            // Happy path: advance through the already-open reader.
            return advance(reader: currentReader, output: currentOutput, targetPTS: stableTime)
        }

        // No open reader yet — first call or after teardown.
        return try await rebuildAndRead(at: stableTime)
    }

    // MARK: - Sequential advance

    /// Read forward through the open reader until we have a sample at or past `targetPTS`.
    private func advance(
        reader: AVAssetReader,
        output: AVAssetReaderTrackOutput,
        targetPTS: CMTime
    ) -> CVPixelBuffer? {
        // Already have a cached frame at/past the target — return it immediately.
        if let lastPTS = lastDeliveredPTS, lastPTS >= targetPTS {
            return lastDeliveredFrame
        }

        while reader.status == .reading {
            guard let sample = output.copyNextSampleBuffer() else {
                // Reader exhausted or encountered an error — mark as done.
                Self.logger.debug("reader exhausted; lastPTS=\(self.lastDeliveredPTS.map { CMTimeGetSeconds($0) } ?? -1, format: .fixed(precision: 3))s")
                teardown()
                return lastDeliveredFrame
            }

            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            guard let pb = CMSampleBufferGetImageBuffer(sample) else {
                // Rare: sample has no image (e.g. gap frames) — skip it.
                continue
            }

            lastDeliveredPTS = pts
            lastDeliveredFrame = pb

            if pts >= targetPTS {
                return pb
            }
        }

        // Reader left .reading state unexpectedly.
        teardown()
        return lastDeliveredFrame
    }

    // MARK: - Rebuild

    /// Tear down any existing reader, build a new one starting at `time`, and read the first frame.
    private func rebuildAndRead(at time: CMTime) async throws -> CVPixelBuffer? {
        teardown()

        let newAsset = AVURLAsset(url: assetURL)
        self.asset = newAsset

        let videoTracks = try await newAsset.loadTracks(withMediaType: .video)
        guard let track = videoTracks.first else {
            Self.logger.error("no video tracks in \(self.assetURL.path, privacy: .public)")
            return nil
        }
        self.videoTrack = track

        let duration = try await newAsset.load(.duration)
        self.assetDuration = duration

        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        trackOutput.alwaysCopiesSampleData = false

        let newReader = try AVAssetReader(asset: newAsset)
        let start = max(time, .zero)
        // Use the loaded duration as the end; fall back to 1 hour for live/unknown assets.
        let end = duration.isValid && duration > .zero
            ? duration
            : CMTime(seconds: 3600, preferredTimescale: 600)
        newReader.timeRange = CMTimeRange(start: start, end: end)

        guard newReader.canAdd(trackOutput) else {
            Self.logger.error("reader cannot add output for \(self.assetURL.path, privacy: .public)")
            return nil
        }
        newReader.add(trackOutput)
        guard newReader.startReading() else {
            Self.logger.error("reader failed to start: \(String(describing: newReader.error), privacy: .public)")
            return nil
        }

        self.reader = newReader
        self.output = trackOutput

        // Advance to the requested PTS (first sample at or after `time`).
        return advance(reader: newReader, output: trackOutput, targetPTS: time)
    }

    // MARK: - Teardown

    private func teardown() {
        reader?.cancelReading()
        reader = nil
        output = nil
        asset = nil
        videoTrack = nil
        lastDeliveredPTS = nil
        // Intentionally keep lastDeliveredFrame so callers see the last good
        // image during seek transitions rather than a blank frame.
    }

    // MARK: - Helpers

    /// Return the CMTime only if it's a valid (non-special) time value.
    private func optionalValid(_ t: CMTime) -> CMTime? {
        t.isValid ? t : nil
    }
}
