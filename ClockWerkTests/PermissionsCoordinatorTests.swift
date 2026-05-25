import XCTest
@testable import ClockWerk

@MainActor
final class PermissionsCoordinatorTests: XCTestCase {
    func test_overallStatus_isReady_whenAllRequiredGranted() {
        let p = PermissionsCoordinator(snapshot: .init(
            screenRecording: .granted,
            microphone: .granted,
            accessibility: .granted,
            camera: .notDetermined
        ))
        XCTAssertEqual(p.overallStatus, .ready)
    }

    func test_overallStatus_isBlocked_whenScreenRecordingDenied() {
        let p = PermissionsCoordinator(snapshot: .init(
            screenRecording: .denied,
            microphone: .granted,
            accessibility: .granted,
            camera: .notDetermined
        ))
        XCTAssertEqual(p.overallStatus, .blocked)
    }

    func test_overallStatus_isDegraded_whenAccessibilityDenied() {
        let p = PermissionsCoordinator(snapshot: .init(
            screenRecording: .granted,
            microphone: .granted,
            accessibility: .denied,
            camera: .notDetermined
        ))
        XCTAssertEqual(p.overallStatus, .degraded)
    }

    func test_settingsURL_forScreenRecording_isCorrect() {
        XCTAssertEqual(
            PermissionsCoordinator.settingsURL(for: .screenRecording).absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        )
    }
}
