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
