import Foundation
import CoreMedia
@testable import ClockWerk

actor FakeMovieWriter: MovieWriter {
    enum Event: Equatable {
        case start
        case startSession(CMTime)
        case append(MovieWriterTrack, droppedReturning: Bool)
        case finish(MovieWriterTrack)
        case finalize
    }

    private(set) var events: [Event] = []
    let outputURL: URL
    var nextAppendReturns: Bool = true
    var finalizeError: Error?

    init(outputURL: URL = URL(fileURLWithPath: "/tmp/fake.mov")) {
        self.outputURL = outputURL
    }

    func setNextAppendReturns(_ value: Bool) {
        nextAppendReturns = value
    }

    func setFinalizeError(_ err: Error?) {
        finalizeError = err
    }

    func start(videoSettings: [String: any Sendable], audioSettings: [String: any Sendable]) async throws {
        events.append(.start)
    }

    func startSession(atSourceTime time: CMTime) async {
        events.append(.startSession(time))
    }

    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool {
        events.append(.append(track, droppedReturning: nextAppendReturns))
        return nextAppendReturns
    }

    func finish(track: MovieWriterTrack) async {
        events.append(.finish(track))
    }

    func finalize() async throws -> URL {
        events.append(.finalize)
        if let err = finalizeError { throw err }
        return outputURL
    }
}
