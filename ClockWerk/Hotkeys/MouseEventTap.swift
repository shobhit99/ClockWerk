import Foundation
import CoreGraphics

protocol MouseEventTap: Actor {
    /// Stream of raw mouse events. Closes when `stop()` is called.
    var events: AsyncStream<MouseTapEvent> { get }
    func start() async throws
    func stop() async
}

enum MouseTapEvent: Equatable, Sendable {
    case moved(x: Double, y: Double, hostNanos: UInt64)
    case mouseDown(button: ButtonId, x: Double, y: Double, hostNanos: UInt64)
    case mouseUp(button: ButtonId, x: Double, y: Double, hostNanos: UInt64)
    case tapDisabled

    enum ButtonId: String, Sendable { case left, right, other }
}
