import XCTest
import Carbon.HIToolbox
@testable import ClockWerk

@MainActor
final class HotkeyManagerTests: XCTestCase {
    func test_defaultStopHotkey_isOptCmdPeriod() {
        let def = HotkeyManager.defaultStopHotkey
        XCTAssertEqual(def.keyCode, UInt32(kVK_ANSI_Period))
        XCTAssertEqual(def.modifiers, UInt32(cmdKey | optionKey))
    }

    func test_registerAndUnregister_doesNotCrash() throws {
        let mgr = HotkeyManager()
        try mgr.register(HotkeyManager.defaultStopHotkey, handler: { })
        mgr.unregisterAll()
    }
}
