import Foundation
import CoreMedia
import AVFoundation

// CMSampleBuffer is internally thread-safe (ref-counted CoreFoundation type); declaring
// @unchecked Sendable lets it cross actor boundaries in Swift 6 strict concurrency mode.
extension CMSampleBuffer: @unchecked @retroactive Sendable {}

enum MovieWriterTrack: String, Sendable {
    case video, mic, systemAudio
}

protocol MovieWriter: Actor {
    /// Open the underlying writer. After this returns, `startSession` can be called.
    func start(videoSettings: [String: any Sendable], audioSettings: [String: any Sendable]) async throws

    /// Anchor the timeline. All subsequent appends use absolute host-clock timestamps.
    func startSession(atSourceTime time: CMTime) async

    /// Append a sample to a track. Returns true if appended, false if dropped (back-pressure).
    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool

    /// Mark a track as finished. Idempotent.
    func finish(track: MovieWriterTrack) async

    /// Flush and close. Must be called after all `finish(track:)` calls. Returns the file URL written to.
    func finalize() async throws -> URL
}

enum MovieWriterError: Error {
    case failedToStart(underlying: Error?)
    case finalizeFailed(underlying: Error?)
}

import os

actor AVAssetWriterMovieWriter: MovieWriter {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "moviewriter")

    private let outputURL: URL
    private var writer: AVAssetWriter?
    private var inputs: [MovieWriterTrack: AVAssetWriterInput] = [:]
    private var finished: Set<MovieWriterTrack> = []
    private var didStart = false
    private var didStartSession = false
    private var sessionStartTime: CMTime = .zero
    private var pendingAudio: [(track: MovieWriterTrack, buffer: CMSampleBuffer)] = []
    private var savedVideoSettings: [String: Any] = [:]
    private var savedAudioSettings: [String: Any] = [:]
    private var appendedVideoFrames: Int = 0
    private var appendedMicSamples: Int = 0
    private var appendedSystemAudioSamples: Int = 0

    init(outputURL: URL) {
        self.outputURL = outputURL
    }

    func start(videoSettings: [String: any Sendable], audioSettings: [String: any Sendable]) async throws {
        precondition(!didStart, "AVAssetWriterMovieWriter.start called twice")
        didStart = true

        try? FileManager.default.removeItem(at: outputURL)

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        } catch {
            throw MovieWriterError.failedToStart(underlying: error)
        }
        writer.shouldOptimizeForNetworkUse = false
        writer.movieTimeScale = 600

        savedVideoSettings = videoSettings as [String: Any]
        savedAudioSettings = audioSettings as [String: Any]

        Self.logger.info("MovieWriter starting at \(self.outputURL.path, privacy: .public)")
        Self.logger.info("  videoSettings=\(String(describing: self.savedVideoSettings), privacy: .public)")
        Self.logger.info("  audioSettings=\(String(describing: self.savedAudioSettings), privacy: .public)")

        // Video input is created lazily on first frame so its dimensions / format
        // exactly match the incoming CMSampleBuffer (avoids encoder mismatch).
        self.writer = writer
    }

    func startSession(atSourceTime time: CMTime) async {
        // Defer the actual startWriting/startSession call until the first video
        // sample, so we can build the AVAssetWriterInput from the sample's format.
        sessionStartTime = time
    }

    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool {
        guard let writer = writer else { return false }
        guard !finished.contains(track) else { return false }

        // First video frame: configure the writer and start the session
        if track == .video, inputs[.video] == nil {
            do {
                try configureWriterFromFirstVideoSample(buffer)
            } catch {
                Self.logger.error("configureWriterFromFirstVideoSample failed: \(String(describing: error), privacy: .public)")
                return false
            }
        }

        // Buffer audio that arrives before the first video frame
        if inputs[.video] == nil {
            pendingAudio.append((track, buffer))
            return true
        }

        guard let input = inputs[track] else { return false }
        guard input.isReadyForMoreMediaData else { return false }

        let ok = input.append(buffer)
        if !ok {
            Self.logger.error("append failed for \(track.rawValue, privacy: .public). writer.status=\(writer.status.rawValue) error=\(String(describing: writer.error), privacy: .public)")
        } else {
            switch track {
            case .video: appendedVideoFrames += 1
            case .mic: appendedMicSamples += 1
            case .systemAudio: appendedSystemAudioSamples += 1
            }
        }
        return ok
    }

    private func configureWriterFromFirstVideoSample(_ buffer: CMSampleBuffer) throws {
        guard let writer = writer else {
            throw MovieWriterError.failedToStart(underlying: nil)
        }
        let formatDesc = CMSampleBufferGetFormatDescription(buffer)
        let dim = formatDesc.map { CMVideoFormatDescriptionGetDimensions($0) } ?? CMVideoDimensions(width: 1920, height: 1080)

        Self.logger.info("First video sample: \(dim.width)×\(dim.height) — building inputs")

        // Build video settings using the actual sample's dimensions
        var videoSettings = savedVideoSettings
        videoSettings[AVVideoWidthKey] = Int(dim.width)
        videoSettings[AVVideoHeightKey] = Int(dim.height)
        if videoSettings[AVVideoCodecKey] == nil {
            videoSettings[AVVideoCodecKey] = AVVideoCodecType.h264.rawValue
        }

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings, sourceFormatHint: formatDesc)
        videoInput.expectsMediaDataInRealTime = true

        let micInput = AVAssetWriterInput(mediaType: .audio, outputSettings: savedAudioSettings)
        micInput.expectsMediaDataInRealTime = true

        let sysInput = AVAssetWriterInput(mediaType: .audio, outputSettings: savedAudioSettings)
        sysInput.expectsMediaDataInRealTime = true

        guard writer.canAdd(videoInput) else {
            Self.logger.error("writer.canAdd(videoInput) is false. writer.error=\(String(describing: writer.error), privacy: .public)")
            throw MovieWriterError.failedToStart(underlying: writer.error)
        }
        writer.add(videoInput)
        if writer.canAdd(micInput) { writer.add(micInput) }
        if writer.canAdd(sysInput) { writer.add(sysInput) }

        inputs = [.video: videoInput, .mic: micInput, .systemAudio: sysInput]

        guard writer.startWriting() else {
            Self.logger.error("writer.startWriting() returned false. error=\(String(describing: writer.error), privacy: .public)")
            throw MovieWriterError.failedToStart(underlying: writer.error)
        }
        let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
        writer.startSession(atSourceTime: pts)
        didStartSession = true
        Self.logger.info("writer started; session anchor = \(CMTimeGetSeconds(pts))s")

        // Flush pending audio that arrived before the first video frame.
        for (t, buf) in pendingAudio {
            guard let input = inputs[t], input.isReadyForMoreMediaData else { continue }
            _ = input.append(buf)
        }
        pendingAudio.removeAll()
    }

    func finish(track: MovieWriterTrack) async {
        guard !finished.contains(track) else { return }
        finished.insert(track)
        inputs[track]?.markAsFinished()
    }

    func finalize() async throws -> URL {
        guard let writer = writer else {
            throw MovieWriterError.finalizeFailed(underlying: nil)
        }
        Self.logger.info("finalize: video=\(self.appendedVideoFrames) mic=\(self.appendedMicSamples) sys=\(self.appendedSystemAudioSamples) writerStatus=\(writer.status.rawValue)")

        // If we never received a video frame, the writer was never started.
        guard didStartSession else {
            Self.logger.error("finalize called but writer never received a video frame; cannot produce a valid file")
            throw MovieWriterError.finalizeFailed(underlying: writer.error)
        }

        await writer.finishWriting()
        Self.logger.info("finishWriting done: status=\(writer.status.rawValue) error=\(String(describing: writer.error), privacy: .public)")
        if writer.status == .failed {
            throw MovieWriterError.finalizeFailed(underlying: writer.error)
        }
        return outputURL
    }
}
