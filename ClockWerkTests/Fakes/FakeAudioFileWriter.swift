import Foundation
import CoreMedia
@testable import ClockWerk

actor FakeAudioFileWriter: AudioFileWriting {
    enum Event: Equatable {
        case start
        case append(droppedReturning: Bool)
        case finalize
    }

    private(set) var events: [Event] = []
    var nextAppendReturns: Bool = true
    var finalizeResult: AudioFileResult = .empty
    var finalizeError: Error?

    let outputURL: URL

    init(outputURL: URL = URL(fileURLWithPath: "/tmp/fake-audio.m4a")) {
        self.outputURL = outputURL
    }

    func setNextAppendReturns(_ value: Bool) {
        nextAppendReturns = value
    }

    func setFinalizeResult(_ result: AudioFileResult) {
        finalizeResult = result
    }

    func setFinalizeError(_ err: Error?) {
        finalizeError = err
    }

    func start() async throws {
        events.append(.start)
    }

    func append(_ buffer: CMSampleBuffer) async -> Bool {
        events.append(.append(droppedReturning: nextAppendReturns))
        return nextAppendReturns
    }

    func finalize() async throws -> AudioFileResult {
        events.append(.finalize)
        if let err = finalizeError { throw err }
        return finalizeResult
    }
}
