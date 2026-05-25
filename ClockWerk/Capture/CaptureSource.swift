import Foundation
import CoreMedia

protocol CaptureSource: Actor {
    /// Permission check + device open. Throws CaptureError on failure.
    func prepare() async throws

    /// Begin emitting samples. `hostTime` is the session anchor.
    func start(at hostTime: CMTime) async throws

    /// Flush, close, finish any AsyncStreams. Idempotent.
    func stop() async
}
