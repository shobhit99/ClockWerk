import Foundation
import CoreMedia
import AVFoundation
import os

// CMFormatDescription is a CFTypeRef (CoreFoundation ref-counted type); it is
// safe to pass across actor/thread boundaries on macOS 14+.
extension CMFormatDescription: @unchecked @retroactive Sendable {}

enum AudioFileResult: Sendable {
    case written(URL)
    case empty
}

/// Protocol that allows BundleWriter to accept either the real AudioFileWriter or
/// a fake in tests. Mirrors the MovieWriter pattern.
protocol AudioFileWriting: Actor {
    func start() async throws
    /// Append a sample buffer. Returns true on success, false if dropped.
    @discardableResult
    func append(_ buffer: CMSampleBuffer) async -> Bool
    func finalize() async throws -> AudioFileResult
}

/// Wraps a single `AVAssetWriter` that records one audio track to an `.m4a` file.
/// The `AVAssetWriterInput` is created lazily on the first appended sample so its
/// `sourceFormatHint` and output settings (sample rate, channel count) exactly match
/// the incoming audio — avoiding the format-mismatch failures seen with pre-configured
/// AAC settings.
actor AudioFileWriter: AudioFileWriting {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "audiowriter")

    private let outputURL: URL
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var didStart = false
    private var didFinalize = false
    private var receivedAnySample = false
    private var dropCount = 0
    private var writerFailed = false

    init(outputURL: URL) {
        self.outputURL = outputURL
    }

    func start() async throws {
        precondition(!didStart, "AudioFileWriter.start called twice")
        didStart = true
        // The AVAssetWriter is not created here because we need the first sample's
        // format description to configure the input. The writer is created on-demand
        // in append(_:).
    }

    @discardableResult
    func append(_ buffer: CMSampleBuffer) async -> Bool {
        guard !writerFailed else { return false }

        // Lazily create the writer + input from the first sample's format description.
        if writer == nil {
            guard let formatDesc = CMSampleBufferGetFormatDescription(buffer) else {
                Self.logger.error("append: no format description on first audio sample; dropping")
                dropCount += 1
                return false
            }
            do {
                try createWriter(formatDescription: formatDesc, firstPTS: CMSampleBufferGetPresentationTimeStamp(buffer))
            } catch {
                Self.logger.error("createWriter failed: \(String(describing: error), privacy: .public)")
                writerFailed = true
                dropCount += 1
                return false
            }
        }

        guard let w = writer, let inp = input else {
            dropCount += 1
            return false
        }

        // Check writer health before appending.
        if w.status == .failed {
            Self.logger.error("writer is in .failed state; error=\(String(describing: w.error), privacy: .public)")
            writerFailed = true
            dropCount += 1
            return false
        }

        guard inp.isReadyForMoreMediaData else {
            dropCount += 1
            return false
        }

        let ok = inp.append(buffer)
        if ok {
            receivedAnySample = true
        } else {
            Self.logger.warning("input.append returned false; status=\(w.status.rawValue) error=\(String(describing: w.error), privacy: .public)")
            dropCount += 1
            // Check if writer entered failed state after the bad append.
            if w.status == .failed {
                Self.logger.error("writer entered .failed after bad append; stopping further appends")
                writerFailed = true
            }
        }
        return ok
    }

    func finalize() async throws -> AudioFileResult {
        guard !didFinalize else {
            return receivedAnySample ? .written(outputURL) : .empty
        }
        didFinalize = true

        guard let w = writer else {
            // start() was called but no sample ever arrived — no file to clean up.
            return .empty
        }

        if dropCount > 0 {
            Self.logger.warning("finalize: \(self.dropCount) sample(s) were dropped")
        }

        if !receivedAnySample {
            // The writer was created but we never successfully appended — remove
            // the partial file so the bundle is clean.
            Self.logger.info("finalize: no audio received; removing \(self.outputURL.path, privacy: .public)")
            try? FileManager.default.removeItem(at: outputURL)
            await w.finishWriting()
            return .empty
        }

        input?.markAsFinished()
        await w.finishWriting()
        Self.logger.info("finalize done: status=\(w.status.rawValue) drops=\(self.dropCount)")

        if w.status == .failed {
            Self.logger.error("writer .failed after finishWriting: \(String(describing: w.error), privacy: .public)")
            try? FileManager.default.removeItem(at: outputURL)
            return .empty
        }
        return .written(outputURL)
    }

    // MARK: - Private helpers

    private func createWriter(formatDescription: CMFormatDescription, firstPTS: CMTime) throws {
        try? FileManager.default.removeItem(at: outputURL)

        let w = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)

        let outputSettings = audioOutputSettings(from: formatDescription)
        Self.logger.info("AudioFileWriter creating input for \(self.outputURL.lastPathComponent, privacy: .public); settings=\(String(describing: outputSettings), privacy: .public)")

        let inp = AVAssetWriterInput(
            mediaType: .audio,
            outputSettings: outputSettings,
            sourceFormatHint: formatDescription
        )
        inp.expectsMediaDataInRealTime = true

        guard w.canAdd(inp) else {
            Self.logger.error("writer.canAdd(audioInput) returned false; error=\(String(describing: w.error), privacy: .public)")
            throw AudioFileWriterError.cannotAddInput(underlying: w.error)
        }
        w.add(inp)

        guard w.startWriting() else {
            Self.logger.error("writer.startWriting() failed; error=\(String(describing: w.error), privacy: .public)")
            throw AudioFileWriterError.startFailed(underlying: w.error)
        }
        w.startSession(atSourceTime: firstPTS)
        Self.logger.info("AudioFileWriter session started; anchor=\(CMTimeGetSeconds(firstPTS))s")

        writer = w
        input = inp
    }

    /// Build AAC output settings that match the source format's native sample rate
    /// and channel count so the encoder does not resample unnecessarily.
    private func audioOutputSettings(from formatDesc: CMFormatDescription) -> [String: Any] {
        var sampleRate: Double = 48_000
        var channelCount: Int = 1

        if let streamDesc = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) {
            if streamDesc.pointee.mSampleRate > 0 {
                sampleRate = streamDesc.pointee.mSampleRate
            }
            if streamDesc.pointee.mChannelsPerFrame > 0 {
                channelCount = Int(streamDesc.pointee.mChannelsPerFrame)
            }
        }

        return [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channelCount,
            AVEncoderBitRateKey: 128_000
        ]
    }
}

enum AudioFileWriterError: Error {
    case cannotAddInput(underlying: Error?)
    case startFailed(underlying: Error?)
}
