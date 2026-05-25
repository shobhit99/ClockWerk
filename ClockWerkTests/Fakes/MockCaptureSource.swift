import Foundation
import CoreMedia
@testable import ClockWerk

actor MockCaptureSource: CaptureSource {
    enum Event: Equatable {
        case prepared
        case started(CMTime)
        case stopped
    }

    private(set) var events: [Event] = []
    var prepareError: Error?
    var startError: Error?

    func setPrepareError(_ e: Error?) { prepareError = e }
    func setStartError(_ e: Error?) { startError = e }

    func prepare() async throws {
        if let e = prepareError { throw e }
        events.append(.prepared)
    }

    func start(at hostTime: CMTime) async throws {
        if let e = startError { throw e }
        events.append(.started(hostTime))
    }

    func stop() async {
        events.append(.stopped)
    }
}
