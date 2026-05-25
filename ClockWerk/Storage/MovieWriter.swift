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

actor AVAssetWriterMovieWriter: MovieWriter {
    private let outputURL: URL
    private var writer: AVAssetWriter?
    private var inputs: [MovieWriterTrack: AVAssetWriterInput] = [:]
    private var finished: Set<MovieWriterTrack> = []
    private var didStart = false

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

        // Cast at the AVFoundation boundary — AVAssetWriterInput expects [String: Any]
        let v = videoSettings as [String: Any]
        let a = audioSettings as [String: Any]

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: v)
        videoInput.expectsMediaDataInRealTime = true

        let micInput = AVAssetWriterInput(mediaType: .audio, outputSettings: a)
        micInput.expectsMediaDataInRealTime = true

        let sysInput = AVAssetWriterInput(mediaType: .audio, outputSettings: a)
        sysInput.expectsMediaDataInRealTime = true

        if writer.canAdd(videoInput) { writer.add(videoInput) }
        if writer.canAdd(micInput)   { writer.add(micInput) }
        if writer.canAdd(sysInput)   { writer.add(sysInput) }

        inputs = [.video: videoInput, .mic: micInput, .systemAudio: sysInput]

        guard writer.startWriting() else {
            throw MovieWriterError.failedToStart(underlying: writer.error)
        }
        self.writer = writer
    }

    func startSession(atSourceTime time: CMTime) async {
        writer?.startSession(atSourceTime: time)
    }

    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool {
        guard let input = inputs[track], input.isReadyForMoreMediaData else { return false }
        guard !finished.contains(track) else { return false }
        return input.append(buffer)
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
        await writer.finishWriting()
        if writer.status == .failed {
            throw MovieWriterError.finalizeFailed(underlying: writer.error)
        }
        return outputURL
    }
}
