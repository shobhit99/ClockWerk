import Foundation
import AppKit
import AVFoundation
import CoreGraphics
import ApplicationServices
import os

@MainActor
final class PermissionsCoordinator: ObservableObject {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "permissions")

    enum Status: Equatable { case notDetermined, granted, denied }
    enum Overall: Equatable { case ready, degraded, blocked }
    enum Kind: CaseIterable, Identifiable {
        case screenRecording, microphone, accessibility, camera
        var id: Self { self }
        var displayName: String {
            switch self {
            case .screenRecording: return "Screen Recording"
            case .microphone: return "Microphone"
            case .accessibility: return "Accessibility (cursor tracking)"
            case .camera: return "Camera (used in later phases)"
            }
        }
        var isRequired: Bool {
            switch self {
            case .screenRecording, .microphone: return true
            case .accessibility, .camera: return false
            }
        }
    }

    struct Snapshot: Equatable {
        var screenRecording: Status
        var microphone: Status
        var accessibility: Status
        var camera: Status
    }

    @Published private(set) var snapshot: Snapshot

    /// Init with a fixed snapshot (for tests).
    init(snapshot: Snapshot) {
        self.snapshot = snapshot
    }

    init() {
        self.snapshot = Self.refreshSnapshot()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(didBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func didBecomeActive() {
        snapshot = Self.refreshSnapshot()
    }

    private static func refreshSnapshot() -> Snapshot {
        Snapshot(
            screenRecording: CGPreflightScreenCaptureAccess() ? .granted : .denied,
            microphone: avStatus(.audio),
            accessibility: AXIsProcessTrusted() ? .granted : .denied,
            camera: avStatus(.video)
        )
    }

    private static func avStatus(_ mediaType: AVMediaType) -> Status {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    var overallStatus: Overall {
        if snapshot.screenRecording != .granted || snapshot.microphone != .granted {
            return .blocked
        }
        if snapshot.accessibility != .granted {
            return .degraded
        }
        return .ready
    }

    func requestMicrophone() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        snapshot = Self.refreshSnapshot()
    }

    func requestCamera() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        snapshot = Self.refreshSnapshot()
    }

    /// Triggers the screen-capture TCC prompt by asking for the shareable content.
    func requestScreenRecording() {
        CGRequestScreenCaptureAccess()
        snapshot = Self.refreshSnapshot()
    }

    static func settingsURL(for kind: Kind) -> URL {
        let suffix: String
        switch kind {
        case .screenRecording: suffix = "Privacy_ScreenCapture"
        case .microphone:      suffix = "Privacy_Microphone"
        case .accessibility:   suffix = "Privacy_Accessibility"
        case .camera:          suffix = "Privacy_Camera"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(suffix)")!
    }

    func openSettings(for kind: Kind) {
        NSWorkspace.shared.open(Self.settingsURL(for: kind))
    }
}
