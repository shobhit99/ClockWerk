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

    func frame(at time: CMTime) async throws -> DecodedFrame? {
        // Normalize to a high-resolution timescale so CMTime arithmetic is stable.
        let stableTimescale: CMTimeScale = 600
        let stableTime = CMTimeConvertScale(time, timescale: stableTimescale, method: .roundHalfAwayFromZero)

        // If the clip has been loaded before, guard against seeking past the end.
        if let dur = optionalValid(assetDuration), stableTime >= dur {
            return makeDecodedFrame()
        }

        // Decide: advance the open reader, or tear down and rebuild?
        if let currentReader = reader, let currentOutput = output, let lastPTS = lastDeliveredPTS {
            let delta = CMTimeGetSeconds(CMTimeSubtract(stableTime, lastPTS))

            if delta < 0 {
                Self.logger.debug("backward seek Δ=\(delta, format: .fixed(precision: 3))s; rebuilding reader")
                return try await rebuildAndRead(at: stableTime)
            }
            if delta > seekThresholdSeconds {
                Self.logger.debug("large forward jump Δ=\(delta, format: .fixed(precision: 3))s; rebuilding reader")
                return try await rebuildAndRead(at: stableTime)
            }
            return advance(reader: currentReader, output: currentOutput, targetPTS: stableTime)
        }

        return try await rebuildAndRead(at: stableTime)
    }

    // MARK: - Sequential advance

    /// Read forward through the open reader until we have a sample at or past `targetPTS`.
    private func advance(
        reader: AVAssetReader,
        output: AVAssetReaderTrackOutput,
        targetPTS: CMTime
    ) -> DecodedFrame? {
        if let lastPTS = lastDeliveredPTS, lastPTS >= targetPTS {
            return makeDecodedFrame()
        }

        while reader.status == .reading {
            guard let sample = output.copyNextSampleBuffer() else {
                // Reader exhausted — snapshot the cached frame BEFORE teardown
                // wipes lastDeliveredPTS, so callers still see the last good
                // image instead of a blank frame at end-of-stream.
                Self.logger.debug("reader exhausted; lastPTS=\(self.lastDeliveredPTS.map { CMTimeGetSeconds($0) } ?? -1, format: .fixed(precision: 3))s")
                let cached = makeDecodedFrame()
                teardown()
                return cached
            }

            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            guard let pb = CMSampleBufferGetImageBuffer(sample) else {
                continue
            }

            lastDeliveredPTS = pts
            lastDeliveredFrame = pb

            if pts >= targetPTS {
                return DecodedFrame(pixelBuffer: pb, pts: pts)
            }
        }

        // Reader left .reading state unexpectedly. Snapshot before teardown.
        let cached = makeDecodedFrame()
        teardown()
        return cached
    }

    // MARK: - Rebuild

    private func rebuildAndRead(at time: CMTime) async throws -> DecodedFrame? {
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

    /// Build a DecodedFrame from the cached last-delivered buffer + PTS. Used on
    /// end-of-stream and rebuild-transition paths where we want the most recent
    /// known-good frame rather than nil.
    private func makeDecodedFrame() -> DecodedFrame? {
        guard let buffer = lastDeliveredFrame, let pts = lastDeliveredPTS else {
            return nil
        }
        return DecodedFrame(pixelBuffer: buffer, pts: pts)
    }

    private func optionalValid(_ t: CMTime) -> CMTime? {
        t.isValid ? t : nil
    }
}
