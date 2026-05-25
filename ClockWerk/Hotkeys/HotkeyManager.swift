import Foundation
import Carbon.HIToolbox
import AppKit

@MainActor
final class HotkeyManager {
    struct HotkeyDefinition: Equatable, Codable {
        var keyCode: UInt32   // kVK_*
        var modifiers: UInt32 // cmdKey | optionKey | ...
    }

    private var registered: [UInt32: (EventHotKeyRef, () -> Void)] = [:]
    private var nextId: UInt32 = 1
    nonisolated(unsafe) private static var sharedHandlerInstalled = false
    nonisolated(unsafe) private static var callbacks: [UInt32: () -> Void] = [:]

    func register(_ def: HotkeyDefinition, handler: @escaping () -> Void) throws {
        Self.installSharedHandlerIfNeeded()

        let id = nextId
        nextId += 1
        let hotKeyId = EventHotKeyID(signature: OSType(0x434C4B57 /* CLKW */), id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(def.keyCode, def.modifiers, hotKeyId, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref = ref else {
            throw HotkeyError.registrationFailed(status: status)
        }
        registered[id] = (ref, handler)
        Self.callbacks[id] = handler
    }

    func unregisterAll() {
        for (_, (ref, _)) in registered {
            UnregisterEventHotKey(ref)
        }
        registered.removeAll()
        Self.callbacks.removeAll()
    }

    static let defaultStopHotkey = HotkeyDefinition(
        keyCode: UInt32(kVK_ANSI_Period),
        modifiers: UInt32(cmdKey | optionKey)
    )

    enum HotkeyError: Error { case registrationFailed(status: OSStatus) }

    private static func installSharedHandlerIfNeeded() {
        guard !sharedHandlerInstalled else { return }
        sharedHandlerInstalled = true

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, eventRef, _ in
            var hotkeyId = EventHotKeyID()
            GetEventParameter(eventRef, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkeyId)
            if let cb = HotkeyManager.callbacks[hotkeyId.id] {
                DispatchQueue.main.async { cb() }
            }
            return noErr
        }, 1, &eventType, nil, nil)
    }
}
