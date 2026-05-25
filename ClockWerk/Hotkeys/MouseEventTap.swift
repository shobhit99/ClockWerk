import Foundation
import CoreGraphics
import os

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

actor CGEventTapMouseEventTap: MouseEventTap {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "cursor")

    nonisolated private let cont: AsyncStream<MouseTapEvent>.Continuation
    nonisolated let events: AsyncStream<MouseTapEvent>

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var thread: Thread?

    init() {
        var c: AsyncStream<MouseTapEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .unbounded) { c = $0 }
        self.cont = c
    }

    func start() async throws {
        precondition(tap == nil)
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.leftMouseUp.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.rightMouseUp.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
            | (1 << CGEventType.otherMouseUp.rawValue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<CGEventTapMouseEventTap>.fromOpaque(refcon).takeUnretainedValue()
                me.handle(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else {
            throw CaptureError.permissionDenied("Accessibility")
        }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        self.runLoopSource = source

        // Capture nonisolated values for the thread closure
        let capturedTap = tap
        let capturedSource = source
        let thread = Thread {
            let rl = CFRunLoopGetCurrent()
            CFRunLoopAddSource(rl, capturedSource, .commonModes)
            CGEvent.tapEnable(tap: capturedTap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "ClockWerk.MouseEventTap"
        thread.start()
        self.thread = thread
    }

    nonisolated private func handle(type: CGEventType, event: CGEvent) {
        let loc = event.location
        let nanos = event.timestamp  // mach absolute time in nanoseconds
        switch type {
        case .mouseMoved:
            cont.yield(.moved(x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .leftMouseDown:
            cont.yield(.mouseDown(button: .left, x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .leftMouseUp:
            cont.yield(.mouseUp(button: .left, x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .rightMouseDown:
            cont.yield(.mouseDown(button: .right, x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .rightMouseUp:
            cont.yield(.mouseUp(button: .right, x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .otherMouseDown:
            cont.yield(.mouseDown(button: .other, x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .otherMouseUp:
            cont.yield(.mouseUp(button: .other, x: Double(loc.x), y: Double(loc.y), hostNanos: nanos))
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            cont.yield(.tapDisabled)
        default:
            break
        }
    }

    func stop() async {
        cont.finish()
        if let tap = tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        self.tap = nil
        self.runLoopSource = nil
        self.thread = nil
    }
}
