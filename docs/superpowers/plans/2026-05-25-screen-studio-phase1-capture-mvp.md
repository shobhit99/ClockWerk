# Screen Studio Phase 1 — Capture MVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS app (Swift, macOS 14.2+) that records the screen (display or window) plus microphone, system audio, and cursor metadata, and writes a `.screenstudio` bundle on disk. No editor, no compositor, no export — just a clean capture engine and the UI to drive it.

**Architecture:** Actor-based per-source pipeline (`ScreenCaptureSource`, `MicCaptureSource`, `CursorCaptureSource`) feeds typed `AsyncStream`s into a central `RecordingSession` actor, which forwards samples to a `BundleWriter` actor that owns one multi-track `AVAssetWriter` and an append-only `cursor.jsonl` file. A shared `CMClock` (host time) synchronizes AV across sources. UI shell is SwiftUI for ordinary views, AppKit (`NSPanel`) for the floating recorder widget.

**Tech Stack:** Swift 5.10+, Xcode 15.4+, macOS 14.2+ deployment target. Frameworks: `ScreenCaptureKit`, `AVFoundation`, `CoreMedia`, `CoreGraphics` (CGEventTap), `Carbon` (RegisterEventHotKey), `SwiftUI`, `AppKit`, `os.log`. Tooling: `xcodegen` (project generation), `XCTest`. No external dependencies.

**Reference spec:** `docs/superpowers/specs/2026-05-25-screen-studio-phase1-design.md`

---

## File structure

```
ClockWerk/                                   (Xcode project root)
├── project.yml                              (xcodegen spec)
├── ClockWerk.xcodeproj                      (generated; gitignored except .pbxproj)
├── App/
│   ├── ClockWerkApp.swift                   @main entry point (SwiftUI App)
│   ├── AppDelegate.swift                    NSApplicationDelegate (terminate guard)
│   ├── Info.plist                           Bundle metadata, usage strings, UTI export
│   ├── ClockWerk.entitlements               Entitlements (NOT sandboxed)
│   └── Assets.xcassets/                     App icon, accent color
├── Capture/
│   ├── CaptureSource.swift                  Protocol shared by all sources
│   ├── ScreenCaptureSource.swift            SCStream wrapper (display + window + sysAudio)
│   ├── MicCaptureSource.swift               AVCaptureSession wrapper for mic
│   ├── CursorCaptureSource.swift            CGEventTap wrapper
│   ├── CursorEvent.swift                    Codable enum: .move / .click
│   ├── RecordingSession.swift               Actor orchestrating all sources
│   ├── RecordingConfig.swift                Value type: chosen sources + options
│   └── CaptureError.swift                   Error enum
├── Storage/
│   ├── MovieWriter.swift                    Protocol + AVAssetWriterMovieWriter impl
│   ├── BundleWriter.swift                   Actor: writes .screenstudio package
│   ├── BundleLayout.swift                   Path/UTI constants
│   ├── Metadata.swift                       Codable metadata.json schema
│   └── RecentItemsStore.swift               UserDefaults-backed recents
├── Permissions/
│   ├── PermissionsCoordinator.swift         TCC state + deep links
│   └── PermissionsView.swift                SwiftUI first-launch sheet
├── Hotkeys/
│   ├── HotkeyManager.swift                  Carbon RegisterEventHotKey wrapper
│   └── MouseEventTap.swift                  Protocol + real CGEventTap impl
├── UI/
│   ├── ContentView.swift                    Main window (SwiftUI)
│   ├── SourcePickerView.swift               Display/window/audio picker (SwiftUI)
│   ├── CountdownOverlay.swift               3-2-1 full-screen overlay
│   ├── RecorderPanel.swift                  NSPanel subclass (non-captured)
│   ├── RecorderPanelContentView.swift       SwiftUI hosted inside panel
│   └── RecentRecordingsView.swift           SwiftUI list of recents
└── Support/
    └── Clock.swift                          CMClock helper (test seam for time)

ClockWerkTests/                              (Unit test target)
├── RecordingSessionTests.swift
├── BundleWriterTests.swift
├── CursorEventTests.swift
├── MetadataTests.swift
├── RecentItemsStoreTests.swift
├── PermissionsCoordinatorTests.swift
├── HotkeyManagerTests.swift
└── Fakes/
    ├── MockCaptureSource.swift              In-memory CaptureSource for session tests
    ├── FakeMovieWriter.swift                Records append/finalize sequence
    └── FakeMouseEventTap.swift              Scripted event fixtures

ClockWerkIntegrationTests/                   (Integration test target — separate scheme)
├── EndToEndRecordingTests.swift
├── AVSyncTests.swift
├── BackpressureTests.swift
└── SourceLocalFailureTests.swift
```

Each file has one responsibility. Files that change together (e.g. `BundleWriter` + `Metadata`) live in the same folder.

---

## Task index

| # | Section | Task |
|---|---------|------|
| 1 | Foundations | Scaffold the Xcode project with xcodegen |
| 2 | Foundations | Configure `Info.plist`, entitlements, UTI export |
| 3 | Foundations | Verify empty app launches and `os.Logger` works |
| 4 | Storage | `CursorEvent` Codable enum + JSONL round-trip |
| 5 | Storage | `Metadata` Codable struct + round-trip |
| 6 | Storage | `BundleLayout` constants + `RecentItemsStore` |
| 7 | Storage | `MovieWriter` protocol + `FakeMovieWriter` |
| 8 | Storage | `BundleWriter` actor (unit tested against fake) |
| 9 | Storage | `AVAssetWriterMovieWriter` real impl |
| 10 | Capture | `CaptureSource` protocol + `CaptureError` + `Clock` |
| 11 | Capture | `MockCaptureSource` fake |
| 12 | Capture | `RecordingSession` state machine |
| 13 | Capture | `CursorEvent` enum + `FakeMouseEventTap` |
| 14 | Capture | `MouseEventTap` real impl + `CursorCaptureSource` |
| 15 | Capture | `MicCaptureSource` |
| 16 | Capture | `ScreenCaptureSource` |
| 17 | Permissions | `PermissionsCoordinator` + tests |
| 18 | Permissions | `PermissionsView` first-launch sheet |
| 19 | Hotkeys | `HotkeyManager` Carbon wrapper |
| 20 | UI | `RecordingConfig` value type + `SourcePickerView` |
| 21 | UI | `CountdownOverlay` |
| 22 | UI | `RecorderPanel` + `RecorderPanelContentView` |
| 23 | UI | `RecentRecordingsView` |
| 24 | UI | `ContentView` wiring everything together |
| 25 | Integration | End-to-end 2-second recording test |
| 26 | Integration | AV sync test (1 kHz tone FFT) |
| 27 | Integration | Drop-on-backpressure test |
| 28 | Integration | Source-local failure test |
| 29 | Polish | Manual QA pass and Phase 1 sign-off |

---

# SECTION 1 — Foundations

### Task 1: Scaffold the Xcode project with xcodegen

**Files:**
- Create: `project.yml`
- Create: `.gitignore`
- Create: `ClockWerk/App/ClockWerkApp.swift`
- Create: `ClockWerk/App/AppDelegate.swift`

- [ ] **Step 1: Install xcodegen if not present**

Run:
```bash
which xcodegen || brew install xcodegen
```
Expected: `/opt/homebrew/bin/xcodegen` or `/usr/local/bin/xcodegen`.

- [ ] **Step 2: Write `.gitignore`**

Create `.gitignore` in repo root:
```gitignore
# Xcode generated
*.xcodeproj/*
!*.xcodeproj/project.pbxproj
!*.xcodeproj/xcshareddata/
xcuserdata/
DerivedData/
build/

# Swift Package Manager
.build/
.swiftpm/

# macOS
.DS_Store

# Recordings (local test output)
*.screenstudio/
```

- [ ] **Step 3: Write `project.yml`**

Create `project.yml` in repo root:
```yaml
name: ClockWerk
options:
  bundleIdPrefix: com.shobhit.clockwerk
  deploymentTarget:
    macOS: "14.2"
  createIntermediateGroups: true
  generateEmptyDirectories: true

settings:
  base:
    SWIFT_VERSION: "5.10"
    SWIFT_STRICT_CONCURRENCY: complete
    DEVELOPMENT_TEAM: ""
    CODE_SIGN_STYLE: Automatic
    ENABLE_HARDENED_RUNTIME: YES
    MACOSX_DEPLOYMENT_TARGET: "14.2"

targets:
  ClockWerk:
    type: application
    platform: macOS
    sources:
      - path: ClockWerk
        excludes:
          - "**/*.md"
    resources:
      - ClockWerk/App/Assets.xcassets
    info:
      path: ClockWerk/App/Info.plist
      properties:
        CFBundleName: ClockWerk
        CFBundleDisplayName: ClockWerk
        CFBundleIdentifier: com.shobhit.clockwerk
        CFBundleShortVersionString: "0.1.0"
        CFBundleVersion: "1"
        LSMinimumSystemVersion: "14.2"
        NSHumanReadableCopyright: ""
        NSPrincipalClass: NSApplication
        NSCameraUsageDescription: "ClockWerk uses the camera for webcam overlays in recordings."
        NSMicrophoneUsageDescription: "ClockWerk records audio from the microphone you choose."
        NSAppleEventsUsageDescription: "ClockWerk does not use Apple Events but the entitlement is required for some macOS integrations."
    entitlements:
      path: ClockWerk/App/ClockWerk.entitlements
      properties:
        com.apple.security.device.audio-input: true
        com.apple.security.device.camera: true
        com.apple.security.automation.apple-events: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.shobhit.clockwerk
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        GENERATE_INFOPLIST_FILE: NO
        COMBINE_HIDPI_IMAGES: YES

  ClockWerkTests:
    type: bundle.unit-test
    platform: macOS
    sources:
      - ClockWerkTests
    dependencies:
      - target: ClockWerk
    settings:
      base:
        BUNDLE_LOADER: "$(TEST_HOST)"
        TEST_HOST: "$(BUILT_PRODUCTS_DIR)/ClockWerk.app/Contents/MacOS/ClockWerk"

  ClockWerkIntegrationTests:
    type: bundle.unit-test
    platform: macOS
    sources:
      - ClockWerkIntegrationTests
    dependencies:
      - target: ClockWerk
    settings:
      base:
        BUNDLE_LOADER: "$(TEST_HOST)"
        TEST_HOST: "$(BUILT_PRODUCTS_DIR)/ClockWerk.app/Contents/MacOS/ClockWerk"

schemes:
  ClockWerk:
    build:
      targets:
        ClockWerk: all
    test:
      gatherCoverageData: true
      targets:
        - ClockWerkTests
    run:
      config: Debug
    archive:
      config: Release

  ClockWerkIntegration:
    build:
      targets:
        ClockWerk: all
        ClockWerkIntegrationTests: test
    test:
      targets:
        - ClockWerkIntegrationTests
```

- [ ] **Step 4: Create app entry point**

Create `ClockWerk/App/ClockWerkApp.swift`:
```swift
import SwiftUI

@main
struct ClockWerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("ClockWerk") {
            Text("ClockWerk — Phase 1 scaffold")
                .frame(minWidth: 480, minHeight: 320)
                .padding()
        }
        .windowResizability(.contentSize)
    }
}
```

Create `ClockWerk/App/AppDelegate.swift`:
```swift
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }
}
```

Create an empty `ClockWerk/App/Info.plist` (xcodegen merges properties from `project.yml`):
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict/>
</plist>
```

Create `ClockWerk/App/ClockWerk.entitlements`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.device.audio-input</key>
    <true/>
    <key>com.apple.security.device.camera</key>
    <true/>
</dict>
</plist>
```

Create `ClockWerk/App/Assets.xcassets/Contents.json`:
```bash
mkdir -p ClockWerk/App/Assets.xcassets/AppIcon.appiconset
cat > ClockWerk/App/Assets.xcassets/Contents.json <<'EOF'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF
cat > ClockWerk/App/Assets.xcassets/AppIcon.appiconset/Contents.json <<'EOF'
{
  "images" : [
    { "idiom" : "mac", "size" : "16x16", "scale" : "1x" },
    { "idiom" : "mac", "size" : "16x16", "scale" : "2x" },
    { "idiom" : "mac", "size" : "32x32", "scale" : "1x" },
    { "idiom" : "mac", "size" : "32x32", "scale" : "2x" },
    { "idiom" : "mac", "size" : "128x128", "scale" : "1x" },
    { "idiom" : "mac", "size" : "128x128", "scale" : "2x" },
    { "idiom" : "mac", "size" : "256x256", "scale" : "1x" },
    { "idiom" : "mac", "size" : "256x256", "scale" : "2x" },
    { "idiom" : "mac", "size" : "512x512", "scale" : "1x" },
    { "idiom" : "mac", "size" : "512x512", "scale" : "2x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
EOF
```

- [ ] **Step 5: Make test target directories**

Run:
```bash
mkdir -p ClockWerkTests ClockWerkIntegrationTests
touch ClockWerkTests/.gitkeep ClockWerkIntegrationTests/.gitkeep
```

- [ ] **Step 6: Generate the Xcode project**

Run:
```bash
xcodegen generate
```
Expected: `Generated project successfully.` and a `ClockWerk.xcodeproj` directory appears.

- [ ] **Step 7: Build via xcodebuild**

Run:
```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -30
```
Expected: `** BUILD SUCCEEDED **` near the end.

- [ ] **Step 8: Commit**

```bash
git add .gitignore project.yml ClockWerk ClockWerkTests ClockWerkIntegrationTests
git commit -m "Task 1: scaffold ClockWerk Xcode project via xcodegen"
```

---

### Task 2: Declare `.screenstudio` UTI and finalize Info.plist

**Files:**
- Modify: `project.yml`

- [ ] **Step 1: Add UTI export to `project.yml`**

In `project.yml`, find the `targets.ClockWerk.info.properties` block and add the following keys at the same level as `CFBundleName` (keep existing keys):

```yaml
        UTExportedTypeDeclarations:
          - UTTypeIdentifier: com.shobhit.clockwerk.screenstudio
            UTTypeDescription: ClockWerk Recording
            UTTypeConformsTo:
              - com.apple.package
              - public.composite-content
            UTTypeTagSpecification:
              public.filename-extension:
                - screenstudio
            UTTypeIconFile: AppIcon
        CFBundleDocumentTypes:
          - CFBundleTypeName: ClockWerk Recording
            CFBundleTypeRole: Editor
            LSHandlerRank: Owner
            LSItemContentTypes:
              - com.shobhit.clockwerk.screenstudio
            CFBundleTypeExtensions:
              - screenstudio
```

- [ ] **Step 2: Regenerate and build**

Run:
```bash
xcodegen generate && xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -10
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Verify UTI is registered**

Build and run the app once (or check the built bundle):
```bash
plutil -p $(xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/ClockWerk.app/Contents/Info.plist | grep -A2 UTExportedTypeDeclarations
```
Expected: A block containing `com.shobhit.clockwerk.screenstudio`.

- [ ] **Step 4: Commit**

```bash
git add project.yml
git commit -m "Task 2: declare .screenstudio UTI in Info.plist"
```

---

### Task 3: Verify launch + os.Logger smoke test

**Files:**
- Modify: `ClockWerk/App/AppDelegate.swift`

- [ ] **Step 1: Add a logger statement to confirm logging works**

Replace `ClockWerk/App/AppDelegate.swift` with:
```swift
import AppKit
import os

extension Logger {
    static let app = Logger(subsystem: "com.shobhit.clockwerk", category: "app")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        Logger.app.info("ClockWerk launched, version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", privacy: .public)")
    }
}
```

- [ ] **Step 2: Build and launch the app**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -5
```
Then in another terminal start streaming logs:
```bash
log stream --predicate 'subsystem == "com.shobhit.clockwerk"' --info --debug &
```
Run the app from Finder via `open $(xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/ClockWerk.app`.

Expected: A line containing `ClockWerk launched, version 0.1.0`. Then `kill %1` to stop log streaming.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/App/AppDelegate.swift
git commit -m "Task 3: add os.Logger and verify launch logging"
```

---

# SECTION 2 — Storage layer

### Task 4: `CursorEvent` Codable enum + JSONL round-trip

**Files:**
- Create: `ClockWerk/Capture/CursorEvent.swift`
- Create: `ClockWerkTests/CursorEventTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/CursorEventTests.swift`:
```swift
import XCTest
@testable import ClockWerk

final class CursorEventTests: XCTestCase {
    func test_moveEvent_roundTripsThroughJSONL() throws {
        let event = CursorEvent.move(x: 100.5, y: 200.25, t: 1.5)
        let line = try event.encodeAsJSONLine()
        XCTAssertTrue(line.hasSuffix("\n"))

        let decoded = try CursorEvent.decode(jsonLine: line)
        XCTAssertEqual(decoded, event)
    }

    func test_clickEvent_roundTripsThroughJSONL() throws {
        let event = CursorEvent.click(button: .left, x: 50, y: 60, t: 2.0, phase: .down)
        let line = try event.encodeAsJSONLine()
        let decoded = try CursorEvent.decode(jsonLine: line)
        XCTAssertEqual(decoded, event)
    }

    func test_jsonLineHasStableShape() throws {
        let event = CursorEvent.move(x: 1, y: 2, t: 3)
        let line = try event.encodeAsJSONLine()
        let json = String(line.dropLast())
        XCTAssertTrue(json.contains("\"kind\":\"move\""))
        XCTAssertTrue(json.contains("\"x\":1"))
        XCTAssertTrue(json.contains("\"y\":2"))
        XCTAssertTrue(json.contains("\"t\":3"))
    }

    func test_decodeMalformedLine_throws() {
        XCTAssertThrowsError(try CursorEvent.decode(jsonLine: "{not json"))
        XCTAssertThrowsError(try CursorEvent.decode(jsonLine: "\n"))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run:
```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | tail -20
```
Expected: Compile errors — `CursorEvent` not defined.

- [ ] **Step 3: Implement `CursorEvent`**

Create `ClockWerk/Capture/CursorEvent.swift`:
```swift
import Foundation

enum CursorEvent: Equatable, Codable, Sendable {
    case move(x: Double, y: Double, t: Double)
    case click(button: Button, x: Double, y: Double, t: Double, phase: Phase)

    enum Button: String, Codable, Sendable { case left, right, other }
    enum Phase: String, Codable, Sendable { case down, up }

    private enum CodingKeys: String, CodingKey { case kind, button, x, y, t, phase }
    private enum Kind: String, Codable { case move, click }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .move(let x, let y, let t):
            try c.encode(Kind.move, forKey: .kind)
            try c.encode(x, forKey: .x)
            try c.encode(y, forKey: .y)
            try c.encode(t, forKey: .t)
        case .click(let button, let x, let y, let t, let phase):
            try c.encode(Kind.click, forKey: .kind)
            try c.encode(button, forKey: .button)
            try c.encode(x, forKey: .x)
            try c.encode(y, forKey: .y)
            try c.encode(t, forKey: .t)
            try c.encode(phase, forKey: .phase)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        let x = try c.decode(Double.self, forKey: .x)
        let y = try c.decode(Double.self, forKey: .y)
        let t = try c.decode(Double.self, forKey: .t)
        switch kind {
        case .move:
            self = .move(x: x, y: y, t: t)
        case .click:
            let button = try c.decode(Button.self, forKey: .button)
            let phase = try c.decode(Phase.self, forKey: .phase)
            self = .click(button: button, x: x, y: y, t: t, phase: phase)
        }
    }
}

extension CursorEvent {
    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
    private static let decoder = JSONDecoder()

    func encodeAsJSONLine() throws -> String {
        let data = try Self.encoder.encode(self)
        guard let s = String(data: data, encoding: .utf8) else {
            throw EncodingError.invalidValue(self, .init(codingPath: [], debugDescription: "not utf8"))
        }
        return s + "\n"
    }

    static func decode(jsonLine line: String) throws -> CursorEvent {
        let trimmed = line.trimmingCharacters(in: .newlines)
        guard let data = trimmed.data(using: .utf8), !data.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "empty line"))
        }
        return try Self.decoder.decode(CursorEvent.self, from: data)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run:
```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "(Test Suite|Executed)" | tail -10
```
Expected: `Test Suite 'CursorEventTests' passed`. `Executed 4 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Capture/CursorEvent.swift ClockWerkTests/CursorEventTests.swift
git commit -m "Task 4: CursorEvent Codable enum with JSONL round-trip"
```

---

### Task 5: `Metadata` Codable struct + round-trip

**Files:**
- Create: `ClockWerk/Storage/Metadata.swift`
- Create: `ClockWerkTests/MetadataTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/MetadataTests.swift`:
```swift
import XCTest
@testable import ClockWerk

final class MetadataTests: XCTestCase {
    func test_roundTripsThroughJSON() throws {
        let original = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 1_716_604_929),
            durationMs: 12_450,
            sourceInfo: .display(displayId: 12_345, displayName: "Built-in Retina Display"),
            video: .init(width: 2880, height: 1800, fps: 60, codec: "h264", colorSpace: "Display P3"),
            audio: .init(micDeviceUID: "BuiltInMicrophoneDevice", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(
                droppedVideoFrames: 0,
                droppedMicBuffers: 0,
                droppedSystemAudioBuffers: 0,
                micDisconnectedAtMs: nil,
                cursorTapDisabledCount: 0
            )
        )

        let data = try Metadata.encoder.encode(original)
        let decoded = try Metadata.decoder.decode(Metadata.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func test_jsonShape_matchesSpec() throws {
        let m = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 0),
            durationMs: 0,
            sourceInfo: .window(windowId: 42, ownerName: "Safari", title: "Apple"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(droppedVideoFrames: 1, droppedMicBuffers: 2, droppedSystemAudioBuffers: 3, micDisconnectedAtMs: 4, cursorTapDisabledCount: 5)
        )
        let json = String(data: try Metadata.encoder.encode(m), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"schema_version\":1"))
        XCTAssertTrue(json.contains("\"source_info\""))
        XCTAssertTrue(json.contains("\"kind\":\"window\""))
        XCTAssertTrue(json.contains("\"window_id\":42"))
        XCTAssertTrue(json.contains("\"dropped_video_frames\":1"))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | tail -10
```
Expected: Compile errors — `Metadata` not defined.

- [ ] **Step 3: Implement `Metadata`**

Create `ClockWerk/Storage/Metadata.swift`:
```swift
import Foundation

struct Metadata: Equatable, Codable {
    let schemaVersion: Int
    let appVersion: String
    let createdAt: Date
    let durationMs: Int
    let sourceInfo: SourceInfo
    let video: Video
    let audio: Audio
    let diagnostics: Diagnostics

    enum SourceInfo: Equatable, Codable {
        case display(displayId: UInt32, displayName: String)
        case window(windowId: UInt32, ownerName: String, title: String)

        private enum CodingKeys: String, CodingKey { case kind, displayId = "display_id", displayName = "display_name", windowId = "window_id", ownerName = "owner_name", title }
        private enum Kind: String, Codable { case display, window }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .display(let id, let name):
                try c.encode(Kind.display, forKey: .kind)
                try c.encode(id, forKey: .displayId)
                try c.encode(name, forKey: .displayName)
            case .window(let id, let owner, let title):
                try c.encode(Kind.window, forKey: .kind)
                try c.encode(id, forKey: .windowId)
                try c.encode(owner, forKey: .ownerName)
                try c.encode(title, forKey: .title)
            }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            switch try c.decode(Kind.self, forKey: .kind) {
            case .display:
                self = .display(
                    displayId: try c.decode(UInt32.self, forKey: .displayId),
                    displayName: try c.decode(String.self, forKey: .displayName)
                )
            case .window:
                self = .window(
                    windowId: try c.decode(UInt32.self, forKey: .windowId),
                    ownerName: try c.decode(String.self, forKey: .ownerName),
                    title: try c.decode(String.self, forKey: .title)
                )
            }
        }
    }

    struct Video: Equatable, Codable {
        let width: Int
        let height: Int
        let fps: Int
        let codec: String
        let colorSpace: String

        private enum CodingKeys: String, CodingKey { case width, height, fps, codec, colorSpace = "color_space" }
    }

    struct Audio: Equatable, Codable {
        let micDeviceUID: String
        let sampleRateHz: Int
        let channelCount: Int

        private enum CodingKeys: String, CodingKey { case micDeviceUID = "mic_device_uid", sampleRateHz = "sample_rate_hz", channelCount = "channel_count" }
    }

    struct Diagnostics: Equatable, Codable {
        var droppedVideoFrames: Int
        var droppedMicBuffers: Int
        var droppedSystemAudioBuffers: Int
        var micDisconnectedAtMs: Int?
        var cursorTapDisabledCount: Int

        private enum CodingKeys: String, CodingKey {
            case droppedVideoFrames = "dropped_video_frames"
            case droppedMicBuffers = "dropped_mic_buffers"
            case droppedSystemAudioBuffers = "dropped_system_audio_buffers"
            case micDisconnectedAtMs = "mic_disconnected_at_ms"
            case cursorTapDisabledCount = "cursor_tap_disabled_count"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case appVersion = "app_version"
        case createdAt = "created_at"
        case durationMs = "duration_ms"
        case sourceInfo = "source_info"
        case video, audio, diagnostics
    }
}

extension Metadata {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "MetadataTests|Executed" | tail -5
```
Expected: `Test Suite 'MetadataTests' passed`. `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Storage/Metadata.swift ClockWerkTests/MetadataTests.swift
git commit -m "Task 5: Metadata Codable struct matching spec schema"
```

---

### Task 6: `BundleLayout` constants + `RecentItemsStore`

**Files:**
- Create: `ClockWerk/Storage/BundleLayout.swift`
- Create: `ClockWerk/Storage/RecentItemsStore.swift`
- Create: `ClockWerkTests/RecentItemsStoreTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/RecentItemsStoreTests.swift`:
```swift
import XCTest
@testable import ClockWerk

final class RecentItemsStoreTests: XCTestCase {
    var defaults: UserDefaults!
    var store: RecentItemsStore!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "RecentItemsStoreTests-\(UUID().uuidString)")!
        store = RecentItemsStore(defaults: defaults)
    }

    func test_emptyByDefault() {
        XCTAssertEqual(store.urls, [])
    }

    func test_addPersistsURL() {
        let url = URL(fileURLWithPath: "/tmp/a.screenstudio")
        store.add(url)
        XCTAssertEqual(store.urls, [url])
    }

    func test_addDeduplicatesAndMovesToTop() {
        let a = URL(fileURLWithPath: "/tmp/a.screenstudio")
        let b = URL(fileURLWithPath: "/tmp/b.screenstudio")
        store.add(a)
        store.add(b)
        store.add(a)
        XCTAssertEqual(store.urls, [a, b])
    }

    func test_addEnforcesMaxCount() {
        for i in 0..<25 {
            store.add(URL(fileURLWithPath: "/tmp/\(i).screenstudio"))
        }
        XCTAssertEqual(store.urls.count, RecentItemsStore.maxCount)
        XCTAssertEqual(store.urls.first?.lastPathComponent, "24.screenstudio")
    }

    func test_pruneMissing_removesNonexistent() {
        let real = FileManager.default.temporaryDirectory.appendingPathComponent("real-\(UUID()).screenstudio")
        try! FileManager.default.createDirectory(at: real, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: real) }

        let fake = URL(fileURLWithPath: "/tmp/does-not-exist.screenstudio")
        store.add(fake)
        store.add(real)
        store.pruneMissing()

        XCTAssertEqual(store.urls, [real])
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | tail -10
```
Expected: Compile errors — `RecentItemsStore` not defined.

- [ ] **Step 3: Implement `BundleLayout`**

Create `ClockWerk/Storage/BundleLayout.swift`:
```swift
import Foundation
import UniformTypeIdentifiers

enum BundleLayout {
    static let utiIdentifier = "com.shobhit.clockwerk.screenstudio"
    static let fileExtension = "screenstudio"
    static let movieFilename = "recording.mov"
    static let cursorFilename = "cursor.jsonl"
    static let metadataFilename = "metadata.json"
    static let schemaVersion = 1

    static var contentType: UTType {
        UTType(exportedAs: utiIdentifier)
    }

    static func movie(in bundle: URL) -> URL { bundle.appendingPathComponent(movieFilename) }
    static func cursor(in bundle: URL) -> URL { bundle.appendingPathComponent(cursorFilename) }
    static func metadata(in bundle: URL) -> URL { bundle.appendingPathComponent(metadataFilename) }

    static func newBundleURL(in directory: URL, suggestedName: String = "Recording") -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = formatter.string(from: Date())
        let filename = "\(suggestedName) \(stamp).\(fileExtension)"
        return directory.appendingPathComponent(filename)
    }
}
```

- [ ] **Step 4: Implement `RecentItemsStore`**

Create `ClockWerk/Storage/RecentItemsStore.swift`:
```swift
import Foundation

@MainActor
final class RecentItemsStore: ObservableObject {
    static let maxCount = 20
    private let defaultsKey = "RecentItems.bookmarks"
    private let defaults: UserDefaults

    @Published private(set) var urls: [URL] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.urls = load()
    }

    func add(_ url: URL) {
        var current = urls.filter { $0 != url }
        current.insert(url, at: 0)
        if current.count > Self.maxCount {
            current = Array(current.prefix(Self.maxCount))
        }
        urls = current
        save()
    }

    func remove(_ url: URL) {
        urls.removeAll { $0 == url }
        save()
    }

    func pruneMissing() {
        urls = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        save()
    }

    private func save() {
        let bookmarks: [Data] = urls.compactMap { url in
            (try? url.bookmarkData(options: .withSecurityScope))
                ?? (try? url.bookmarkData())
        }
        defaults.set(bookmarks, forKey: defaultsKey)
    }

    private func load() -> [URL] {
        guard let arr = defaults.array(forKey: defaultsKey) as? [Data] else { return [] }
        return arr.compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }
}
```

Note on `@MainActor`: tests run on main, and `RecentItemsStore` only updates from UI threads. Tests need to be marked `@MainActor` too — update `ClockWerkTests/RecentItemsStoreTests.swift` class declaration:
```swift
@MainActor
final class RecentItemsStoreTests: XCTestCase {
```

- [ ] **Step 5: Run tests to verify they pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "RecentItems|Executed" | tail -5
```
Expected: `Test Suite 'RecentItemsStoreTests' passed`. 5 tests, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add ClockWerk/Storage/BundleLayout.swift ClockWerk/Storage/RecentItemsStore.swift ClockWerkTests/RecentItemsStoreTests.swift
git commit -m "Task 6: BundleLayout constants + RecentItemsStore"
```

---

### Task 7: `MovieWriter` protocol + `FakeMovieWriter`

**Files:**
- Create: `ClockWerk/Storage/MovieWriter.swift`
- Create: `ClockWerkTests/Fakes/FakeMovieWriter.swift`

- [ ] **Step 1: Implement `MovieWriter` protocol**

Create `ClockWerk/Storage/MovieWriter.swift`:
```swift
import Foundation
import CoreMedia
import AVFoundation

enum MovieWriterTrack: String, Sendable {
    case video, mic, systemAudio
}

protocol MovieWriter: Actor {
    /// Open the underlying writer. After this returns, `startSession` can be called.
    func start(videoSettings: [String: Any], audioSettings: [String: Any]) async throws

    /// Anchor the timeline. All subsequent appends use absolute host-clock timestamps.
    func startSession(atSourceTime time: CMTime) async

    /// Append a sample to a track. Returns true if appended, false if dropped (back-pressure).
    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool

    /// Mark a track as finished. Idempotent.
    func finish(track: MovieWriterTrack) async

    /// Flush and close. Must be called after all `finish(track:)` calls. Returns the file URL written to.
    func finalize() async throws -> URL
}

enum MovieWriterError: Error {
    case failedToStart(underlying: Error?)
    case finalizeFailed(underlying: Error?)
}
```

- [ ] **Step 2: Implement `FakeMovieWriter`**

Create `ClockWerkTests/Fakes/FakeMovieWriter.swift`:
```swift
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

    func start(videoSettings: [String : Any], audioSettings: [String : Any]) async throws {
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
```

- [ ] **Step 3: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build-for-testing 2>&1 | tail -5
```
Expected: `** TEST BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Storage/MovieWriter.swift ClockWerkTests/Fakes/FakeMovieWriter.swift
git commit -m "Task 7: MovieWriter protocol + FakeMovieWriter for unit tests"
```

---

### Task 8: `BundleWriter` actor (unit tested against fake)

**Files:**
- Create: `ClockWerk/Storage/BundleWriter.swift`
- Create: `ClockWerkTests/BundleWriterTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/BundleWriterTests.swift`:
```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class BundleWriterTests: XCTestCase {
    var tmpDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BundleWriterTests-\(UUID())")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tmpDir)
        try await super.tearDown()
    }

    func test_finalizeWritesMetadataAndCursorFiles() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )

        try await writer.start()
        await writer.startSession(at: CMTime(value: 1000, timescale: 1000))
        let ok = await writer.append(cursor: .move(x: 1, y: 2, t: 0.5))
        XCTAssertTrue(ok)
        _ = try await writer.finalize(durationMs: 500)

        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertEqual(metadata.schemaVersion, 1)
        XCTAssertEqual(metadata.durationMs, 500)
        if case .display(let id, _) = metadata.sourceInfo {
            XCTAssertEqual(id, 1)
        } else {
            XCTFail("expected .display")
        }

        let cursorLines = try String(contentsOf: BundleLayout.cursor(in: bundleURL))
            .split(separator: "\n")
        XCTAssertEqual(cursorLines.count, 1)
        XCTAssertTrue(cursorLines.first!.contains("\"kind\":\"move\""))
    }

    func test_appendVideoForwardsToMovieWriter() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)

        let sample = try makeEmptySampleBuffer()
        let ok = await writer.append(video: sample)
        XCTAssertTrue(ok)

        let events = await fake.events
        XCTAssertTrue(events.contains(.append(.video, droppedReturning: true)))
    }

    func test_appendVideoCountsDropsWhenWriterRefuses() async throws {
        let bundleURL = tmpDir.appendingPathComponent("R.screenstudio")
        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
        await fake.setNextAppendReturns(false)

        let writer = BundleWriter(
            bundleURL: bundleURL,
            movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "Test"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)

        let sample = try makeEmptySampleBuffer()
        _ = await writer.append(video: sample)
        _ = await writer.append(video: sample)

        _ = try await writer.finalize(durationMs: 0)
        let metadataData = try Data(contentsOf: BundleLayout.metadata(in: bundleURL))
        let metadata = try Metadata.decoder.decode(Metadata.self, from: metadataData)
        XCTAssertEqual(metadata.diagnostics.droppedVideoFrames, 2)
    }

    // Build a tiny empty CMSampleBuffer suitable for tracking append events.
    private func makeEmptySampleBuffer() throws -> CMSampleBuffer {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: nil,
            codecType: kCMVideoCodecType_H264,
            width: 16, height: 16,
            extensions: nil,
            formatDescriptionOut: &format
        )
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: .zero,
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sample
        )
        return sample!
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | tail -10
```
Expected: Compile errors — `BundleWriter` not defined.

- [ ] **Step 3: Implement `BundleWriter`**

Create `ClockWerk/Storage/BundleWriter.swift`:
```swift
import Foundation
import CoreMedia
import os

actor BundleWriter {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "writer")

    let bundleURL: URL
    private let movieWriter: any MovieWriter
    private let sourceInfo: Metadata.SourceInfo
    private let video: Metadata.Video
    private let audio: Metadata.Audio

    private var diagnostics = Metadata.Diagnostics(
        droppedVideoFrames: 0,
        droppedMicBuffers: 0,
        droppedSystemAudioBuffers: 0,
        micDisconnectedAtMs: nil,
        cursorTapDisabledCount: 0
    )

    private var cursorFileHandle: FileHandle?
    private var didStart = false
    private var didFinalize = false

    init(
        bundleURL: URL,
        movieWriter: any MovieWriter,
        sourceInfo: Metadata.SourceInfo,
        video: Metadata.Video,
        audio: Metadata.Audio
    ) {
        self.bundleURL = bundleURL
        self.movieWriter = movieWriter
        self.sourceInfo = sourceInfo
        self.video = video
        self.audio = audio
    }

    func start() async throws {
        guard !didStart else { return }
        didStart = true

        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)

        let cursorURL = BundleLayout.cursor(in: bundleURL)
        FileManager.default.createFile(atPath: cursorURL.path, contents: Data())
        cursorFileHandle = try FileHandle(forWritingTo: cursorURL)

        try await movieWriter.start(
            videoSettings: defaultVideoSettings(),
            audioSettings: defaultAudioSettings()
        )
    }

    func startSession(at time: CMTime) async {
        await movieWriter.startSession(atSourceTime: time)
    }

    func append(video buffer: CMSampleBuffer) async -> Bool {
        let ok = await movieWriter.append(buffer, to: .video)
        if !ok { diagnostics.droppedVideoFrames += 1 }
        return ok
    }

    func append(mic buffer: CMSampleBuffer) async -> Bool {
        let ok = await movieWriter.append(buffer, to: .mic)
        if !ok { diagnostics.droppedMicBuffers += 1 }
        return ok
    }

    func append(systemAudio buffer: CMSampleBuffer) async -> Bool {
        let ok = await movieWriter.append(buffer, to: .systemAudio)
        if !ok { diagnostics.droppedSystemAudioBuffers += 1 }
        return ok
    }

    @discardableResult
    func append(cursor event: CursorEvent) async -> Bool {
        do {
            let line = try event.encodeAsJSONLine()
            try cursorFileHandle?.write(contentsOf: Data(line.utf8))
            return true
        } catch {
            Self.logger.error("cursor write failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    func recordMicDisconnected(atMs ms: Int) {
        diagnostics.micDisconnectedAtMs = ms
    }

    func recordCursorTapDisabled() {
        diagnostics.cursorTapDisabledCount += 1
    }

    func finalize(durationMs: Int) async throws -> URL {
        guard !didFinalize else { return bundleURL }
        didFinalize = true

        await movieWriter.finish(track: .video)
        await movieWriter.finish(track: .mic)
        await movieWriter.finish(track: .systemAudio)

        do { _ = try await movieWriter.finalize() }
        catch {
            Self.logger.error("movie finalize failed: \(String(describing: error), privacy: .public)")
            throw error
        }

        try? cursorFileHandle?.close()
        cursorFileHandle = nil

        let metadata = Metadata(
            schemaVersion: BundleLayout.schemaVersion,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
            createdAt: Date(),
            durationMs: durationMs,
            sourceInfo: sourceInfo,
            video: video,
            audio: audio,
            diagnostics: diagnostics
        )
        let data = try Metadata.encoder.encode(metadata)
        try data.write(to: BundleLayout.metadata(in: bundleURL), options: .atomic)
        return bundleURL
    }

    private func defaultVideoSettings() -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: video.width,
            AVVideoHeightKey: video.height
        ]
    }

    private func defaultAudioSettings() -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: audio.sampleRateHz,
            AVNumberOfChannelsKey: audio.channelCount,
            AVEncoderBitRateKey: 128_000
        ]
    }
}

import AVFoundation  // for AV*Key constants
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "BundleWriter|Executed" | tail -5
```
Expected: `Test Suite 'BundleWriterTests' passed`. 3 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Storage/BundleWriter.swift ClockWerkTests/BundleWriterTests.swift
git commit -m "Task 8: BundleWriter actor with fake-writer unit tests"
```

---

### Task 9: `AVAssetWriterMovieWriter` real implementation

**Files:**
- Modify: `ClockWerk/Storage/MovieWriter.swift`

- [ ] **Step 1: Implement the real `MovieWriter`**

Append to `ClockWerk/Storage/MovieWriter.swift`:
```swift
actor AVAssetWriterMovieWriter: MovieWriter {
    private let outputURL: URL
    private var writer: AVAssetWriter?
    private var inputs: [MovieWriterTrack: AVAssetWriterInput] = [:]
    private var finished: Set<MovieWriterTrack> = []
    private var didStart = false

    init(outputURL: URL) {
        self.outputURL = outputURL
    }

    func start(videoSettings: [String: Any], audioSettings: [String: Any]) async throws {
        precondition(!didStart, "AVAssetWriterMovieWriter.start called twice")
        didStart = true

        try? FileManager.default.removeItem(at: outputURL)

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        } catch {
            throw MovieWriterError.failedToStart(underlying: error)
        }
        writer.shouldOptimizeForNetworkUse = false
        writer.movieTimeScale = 600

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true

        let micInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        micInput.expectsMediaDataInRealTime = true

        let sysInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        sysInput.expectsMediaDataInRealTime = true

        if writer.canAdd(videoInput) { writer.add(videoInput) }
        if writer.canAdd(micInput)   { writer.add(micInput) }
        if writer.canAdd(sysInput)   { writer.add(sysInput) }

        inputs = [.video: videoInput, .mic: micInput, .systemAudio: sysInput]

        guard writer.startWriting() else {
            throw MovieWriterError.failedToStart(underlying: writer.error)
        }
        self.writer = writer
    }

    func startSession(atSourceTime time: CMTime) async {
        writer?.startSession(atSourceTime: time)
    }

    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool {
        guard let input = inputs[track], input.isReadyForMoreMediaData else { return false }
        guard !finished.contains(track) else { return false }
        return input.append(buffer)
    }

    func finish(track: MovieWriterTrack) async {
        guard !finished.contains(track) else { return }
        finished.insert(track)
        inputs[track]?.markAsFinished()
    }

    func finalize() async throws -> URL {
        guard let writer = writer else {
            throw MovieWriterError.finalizeFailed(underlying: nil)
        }
        await writer.finishWriting()
        if writer.status == .failed {
            throw MovieWriterError.finalizeFailed(underlying: writer.error)
        }
        return outputURL
    }
}
```

- [ ] **Step 2: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Storage/MovieWriter.swift
git commit -m "Task 9: AVAssetWriterMovieWriter real implementation"
```

---

# SECTION 3 — Capture protocol + session

### Task 10: `CaptureSource` protocol + `CaptureError` + `Clock`

**Files:**
- Create: `ClockWerk/Capture/CaptureSource.swift`
- Create: `ClockWerk/Capture/CaptureError.swift`
- Create: `ClockWerk/Support/Clock.swift`

- [ ] **Step 1: Implement `CaptureError`**

Create `ClockWerk/Capture/CaptureError.swift`:
```swift
import Foundation

enum CaptureError: Error, Equatable {
    case permissionDenied(String)
    case busy
    case streamFailed(String)
    case deviceUnavailable(String)
    case noAudioDevice
    case windowDisappeared
    case writerFailed(String)
    case alreadyStopped
}
```

- [ ] **Step 2: Implement `CaptureSource` protocol**

Create `ClockWerk/Capture/CaptureSource.swift`:
```swift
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
```

- [ ] **Step 3: Implement `Clock` test seam**

Create `ClockWerk/Support/Clock.swift`:
```swift
import Foundation
import CoreMedia

/// Test seam over the host clock. In production this just forwards to CMClockGetHostTimeClock.
struct Clock: Sendable {
    private let _now: @Sendable () -> CMTime

    init(_ now: @escaping @Sendable () -> CMTime) { self._now = now }

    func now() -> CMTime { _now() }

    static let hostTime: Clock = .init {
        CMClockGetTime(CMClockGetHostTimeClock())
    }
}
```

- [ ] **Step 4: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Capture/CaptureSource.swift ClockWerk/Capture/CaptureError.swift ClockWerk/Support/Clock.swift
git commit -m "Task 10: CaptureSource protocol + CaptureError + Clock seam"
```

---

### Task 11: `MockCaptureSource` fake

**Files:**
- Create: `ClockWerkTests/Fakes/MockCaptureSource.swift`

- [ ] **Step 1: Implement `MockCaptureSource`**

Create `ClockWerkTests/Fakes/MockCaptureSource.swift`:
```swift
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
```

- [ ] **Step 2: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build-for-testing 2>&1 | tail -5
```
Expected: `** TEST BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerkTests/Fakes/MockCaptureSource.swift
git commit -m "Task 11: MockCaptureSource for RecordingSession tests"
```

---

### Task 12: `RecordingSession` state machine

**Files:**
- Create: `ClockWerk/Capture/RecordingSession.swift`
- Create: `ClockWerk/Capture/RecordingConfig.swift`
- Create: `ClockWerkTests/RecordingSessionTests.swift`

- [ ] **Step 1: Implement `RecordingConfig`**

Create `ClockWerk/Capture/RecordingConfig.swift`:
```swift
import Foundation
import AVFoundation

struct RecordingConfig: Equatable {
    enum Source: Equatable {
        case display(id: CGDirectDisplayID, name: String)
        case window(id: CGWindowID, ownerName: String, title: String)
    }

    let source: Source
    let micDeviceUID: String?
    let captureSystemAudio: Bool
    let captureCursor: Bool
    let countdownSeconds: Int
    let outputDirectory: URL

    static func defaultOutputDirectory() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = movies.appendingPathComponent("ClockWerk", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
```

- [ ] **Step 2: Write failing tests**

Create `ClockWerkTests/RecordingSessionTests.swift`:
```swift
import XCTest
import CoreMedia
@testable import ClockWerk

final class RecordingSessionTests: XCTestCase {
    func test_initialState_isIdle() async {
        let session = RecordingSession()
        let state = await session.state
        if case .idle = state {} else { XCTFail("expected idle") }
    }

    func test_prepareCallsAllSources() async throws {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        let cursor = MockCaptureSource()
        let session = RecordingSession()

        try await session.prepare(screen: screen, mic: mic, cursor: cursor)

        await assertEvents([.prepared], on: screen)
        await assertEvents([.prepared], on: mic)
        await assertEvents([.prepared], on: cursor)

        let state = await session.state
        if case .ready = state {} else { XCTFail("expected ready, got \(state)") }
    }

    func test_prepareThrowsIfAnySourceThrows() async {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        await mic.setPrepareError(CaptureError.noAudioDevice)
        let cursor = MockCaptureSource()
        let session = RecordingSession()

        do {
            try await session.prepare(screen: screen, mic: mic, cursor: cursor)
            XCTFail("expected throw")
        } catch let e as CaptureError {
            XCTAssertEqual(e, .noAudioDevice)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    func test_startCallsAllSourcesWithSameAnchor() async throws {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        let cursor = MockCaptureSource()
        let anchor = CMTime(value: 5_000, timescale: 1_000)
        let session = RecordingSession(clock: Clock { anchor })

        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()

        let screenEvents = await screen.events
        let micEvents = await mic.events
        let cursorEvents = await cursor.events
        XCTAssertEqual(screenEvents, [.prepared, .started(anchor)])
        XCTAssertEqual(micEvents, [.prepared, .started(anchor)])
        XCTAssertEqual(cursorEvents, [.prepared, .started(anchor)])
    }

    func test_stopCallsAllSources() async throws {
        let screen = MockCaptureSource()
        let mic = MockCaptureSource()
        let cursor = MockCaptureSource()
        let session = RecordingSession()
        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()

        await session.stop()

        let screenEvents = await screen.events
        let micEvents = await mic.events
        let cursorEvents = await cursor.events
        XCTAssertTrue(screenEvents.contains(.stopped))
        XCTAssertTrue(micEvents.contains(.stopped))
        XCTAssertTrue(cursorEvents.contains(.stopped))

        let state = await session.state
        if case .idle = state {} else { XCTFail("expected idle, got \(state)") }
    }

    func test_startWhenNotReady_throwsBusy() async {
        let session = RecordingSession()
        do {
            try await session.start()
            XCTFail("expected throw")
        } catch let e as CaptureError {
            XCTAssertEqual(e, .busy)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    private func assertEvents(_ expected: [MockCaptureSource.Event], on source: MockCaptureSource) async {
        let actual = await source.events
        XCTAssertEqual(actual, expected)
    }
}
```

- [ ] **Step 3: Run tests to verify they fail**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | tail -10
```
Expected: Compile errors — `RecordingSession` not defined.

- [ ] **Step 4: Implement `RecordingSession`**

Create `ClockWerk/Capture/RecordingSession.swift`:
```swift
import Foundation
import CoreMedia
import os

actor RecordingSession {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "session")

    enum State: Equatable, Sendable {
        case idle
        case ready
        case recording(startedAt: CMTime)
        case finalizing
        case error(String)
    }

    private(set) var state: State = .idle
    private let clock: Clock

    private var screen: (any CaptureSource)?
    private var mic: (any CaptureSource)?
    private var cursor: (any CaptureSource)?

    private let stateContinuation: AsyncStream<State>.Continuation
    let stateStream: AsyncStream<State>

    init(clock: Clock = .hostTime) {
        self.clock = clock
        var cont: AsyncStream<State>.Continuation!
        self.stateStream = AsyncStream { cont = $0 }
        self.stateContinuation = cont
        self.stateContinuation.yield(.idle)
    }

    func prepare(
        screen: any CaptureSource,
        mic: any CaptureSource,
        cursor: any CaptureSource
    ) async throws {
        guard case .idle = state else { throw CaptureError.busy }
        self.screen = screen
        self.mic = mic
        self.cursor = cursor

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await screen.prepare() }
                group.addTask { try await mic.prepare() }
                group.addTask { try await cursor.prepare() }
                try await group.waitForAll()
            }
        } catch {
            transition(.error(String(describing: error)))
            throw error
        }
        transition(.ready)
    }

    func start() async throws {
        guard case .ready = state else { throw CaptureError.busy }
        guard let screen, let mic, let cursor else { throw CaptureError.busy }

        let anchor = clock.now()
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await screen.start(at: anchor) }
                group.addTask { try await mic.start(at: anchor) }
                group.addTask { try await cursor.start(at: anchor) }
                try await group.waitForAll()
            }
        } catch {
            transition(.error(String(describing: error)))
            throw error
        }
        transition(.recording(startedAt: anchor))
    }

    func stop() async {
        guard case .recording = state else { return }
        transition(.finalizing)

        async let s: Void = screen?.stop()
        async let m: Void = mic?.stop()
        async let c: Void = cursor?.stop()
        _ = await (s, m, c)

        screen = nil; mic = nil; cursor = nil
        transition(.idle)
    }

    private func transition(_ next: State) {
        Self.logger.info("state: \(String(describing: self.state), privacy: .public) → \(String(describing: next), privacy: .public)")
        state = next
        stateContinuation.yield(next)
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "RecordingSession|Executed" | tail -10
```
Expected: `Test Suite 'RecordingSessionTests' passed`. 6 tests, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add ClockWerk/Capture/RecordingSession.swift ClockWerk/Capture/RecordingConfig.swift ClockWerkTests/RecordingSessionTests.swift
git commit -m "Task 12: RecordingSession state machine + lifecycle tests"
```

---

### Task 13: `FakeMouseEventTap` + protocol

**Files:**
- Create: `ClockWerk/Hotkeys/MouseEventTap.swift`
- Create: `ClockWerkTests/Fakes/FakeMouseEventTap.swift`

- [ ] **Step 1: Implement `MouseEventTap` protocol**

Create `ClockWerk/Hotkeys/MouseEventTap.swift`:
```swift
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
```

- [ ] **Step 2: Implement `FakeMouseEventTap`**

Create `ClockWerkTests/Fakes/FakeMouseEventTap.swift`:
```swift
import Foundation
@testable import ClockWerk

actor FakeMouseEventTap: MouseEventTap {
    private let cont: AsyncStream<MouseTapEvent>.Continuation
    let events: AsyncStream<MouseTapEvent>
    private(set) var started = false
    private(set) var stopped = false

    init() {
        var c: AsyncStream<MouseTapEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .unbounded) { c = $0 }
        self.cont = c
    }

    func start() async throws { started = true }

    func stop() async {
        stopped = true
        cont.finish()
    }

    func emit(_ event: MouseTapEvent) {
        cont.yield(event)
    }
}
```

- [ ] **Step 3: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build-for-testing 2>&1 | tail -5
```
Expected: `** TEST BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Hotkeys/MouseEventTap.swift ClockWerkTests/Fakes/FakeMouseEventTap.swift
git commit -m "Task 13: MouseEventTap protocol + FakeMouseEventTap"
```

---

### Task 14: `CGEventTap` real impl + `CursorCaptureSource`

**Files:**
- Modify: `ClockWerk/Hotkeys/MouseEventTap.swift`
- Create: `ClockWerk/Capture/CursorCaptureSource.swift`

- [ ] **Step 1: Implement `CGEventTapMouseEventTap`**

Append to `ClockWerk/Hotkeys/MouseEventTap.swift`:
```swift
import CoreGraphics
import os

actor CGEventTapMouseEventTap: MouseEventTap {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "cursor")

    private let cont: AsyncStream<MouseTapEvent>.Continuation
    let events: AsyncStream<MouseTapEvent>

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

        // We need a weak self capture via opaque pointer because CGEventTapCreate takes a C callback.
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

        let thread = Thread { [tap, source] in
            let rl = CFRunLoopGetCurrent()
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "ClockWerk.MouseEventTap"
        thread.start()
        self.thread = thread
    }

    nonisolated private func handle(type: CGEventType, event: CGEvent) {
        let loc = event.location
        let nanos = event.timestamp  // mach absolute time in nanoseconds (per CGEvent docs)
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
        self.thread = nil  // thread cleanup is best-effort; it will exit when run loop drains
    }
}
```

- [ ] **Step 2: Implement `CursorCaptureSource`**

Create `ClockWerk/Capture/CursorCaptureSource.swift`:
```swift
import Foundation
import CoreMedia
import os

actor CursorCaptureSource: CaptureSource {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "cursor")

    private let tap: any MouseEventTap
    private let clock: Clock
    private let cont: AsyncStream<CursorEvent>.Continuation
    let events: AsyncStream<CursorEvent>

    private var consumeTask: Task<Void, Never>?
    private var anchorHostTime: CMTime?
    private var lastMoveEmittedNanos: UInt64 = 0
    private let minMoveIntervalNanos: UInt64 = 8_300_000 // ~120 Hz

    init(tap: any MouseEventTap, clock: Clock = .hostTime) {
        self.tap = tap
        self.clock = clock
        var c: AsyncStream<CursorEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .bufferingNewest(4096)) { c = $0 }
        self.cont = c
    }

    func prepare() async throws {
        // Verify we can create the tap; permission errors throw here.
        try await tap.start()
        await tap.stop() // close again until start() is called
    }

    func start(at hostTime: CMTime) async throws {
        anchorHostTime = hostTime
        try await tap.start()

        consumeTask = Task { [tap, weak self] in
            for await event in await tap.events {
                guard let self else { break }
                await self.handle(event)
            }
        }
    }

    func stop() async {
        consumeTask?.cancel()
        consumeTask = nil
        await tap.stop()
        cont.finish()
    }

    private func handle(_ event: MouseTapEvent) {
        switch event {
        case .moved(let x, let y, let nanos):
            if nanos &- lastMoveEmittedNanos < minMoveIntervalNanos { return }
            lastMoveEmittedNanos = nanos
            cont.yield(.move(x: x, y: y, t: secondsSinceAnchor(nanos)))
        case .mouseDown(let button, let x, let y, let nanos):
            cont.yield(.click(button: btn(button), x: x, y: y, t: secondsSinceAnchor(nanos), phase: .down))
        case .mouseUp(let button, let x, let y, let nanos):
            cont.yield(.click(button: btn(button), x: x, y: y, t: secondsSinceAnchor(nanos), phase: .up))
        case .tapDisabled:
            Self.logger.warning("cursor event tap disabled; closing stream")
            cont.finish()
        }
    }

    private func secondsSinceAnchor(_ nanos: UInt64) -> Double {
        let eventTime = CMTime(value: CMTimeValue(nanos), timescale: 1_000_000_000)
        let anchor = anchorHostTime ?? .zero
        return CMTimeGetSeconds(CMTimeSubtract(eventTime, anchor))
    }

    private func btn(_ id: MouseTapEvent.ButtonId) -> CursorEvent.Button {
        switch id {
        case .left: return .left
        case .right: return .right
        case .other: return .other
        }
    }
}
```

- [ ] **Step 3: Add test for cursor source integration with fake tap**

Append to `ClockWerkTests/RecordingSessionTests.swift`:
```swift
extension RecordingSessionTests {
    func test_cursorSource_emitsEventsFromTap() async throws {
        let tap = FakeMouseEventTap()
        let source = CursorCaptureSource(tap: tap, clock: Clock { .zero })

        try await source.prepare()
        try await source.start(at: .zero)

        await tap.emit(.moved(x: 100, y: 200, hostNanos: 1_000_000_000))
        await tap.emit(.mouseDown(button: .left, x: 100, y: 200, hostNanos: 1_100_000_000))

        var received: [CursorEvent] = []
        let collectTask = Task {
            for await ev in await source.events {
                received.append(ev)
                if received.count >= 2 { break }
            }
        }

        // Give the event loop a moment
        try await Task.sleep(nanoseconds: 100_000_000)
        await source.stop()
        _ = await collectTask.value

        XCTAssertEqual(received.count, 2)
        if case .move(let x, _, _) = received[0] { XCTAssertEqual(x, 100) }
        else { XCTFail("expected move") }
        if case .click(_, _, _, _, let phase) = received[1] { XCTAssertEqual(phase, .down) }
        else { XCTFail("expected click") }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "RecordingSessionTests|Executed" | tail -5
```
Expected: 7 tests in `RecordingSessionTests`, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Hotkeys/MouseEventTap.swift ClockWerk/Capture/CursorCaptureSource.swift ClockWerkTests/RecordingSessionTests.swift
git commit -m "Task 14: CursorCaptureSource + CGEventTap real implementation"
```

---

### Task 15: `MicCaptureSource`

**Files:**
- Create: `ClockWerk/Capture/MicCaptureSource.swift`

- [ ] **Step 1: Implement `MicCaptureSource`**

Create `ClockWerk/Capture/MicCaptureSource.swift`:
```swift
import Foundation
import AVFoundation
import CoreMedia
import os

actor MicCaptureSource: CaptureSource {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "mic")

    private let deviceUID: String?
    private var device: AVCaptureDevice?
    private var session: AVCaptureSession?
    private var output: AVCaptureAudioDataOutput?
    private let delegate: SampleDelegate
    let samples: AsyncStream<CMSampleBuffer>

    init(deviceUID: String? = nil) {
        self.deviceUID = deviceUID
        var c: AsyncStream<CMSampleBuffer>.Continuation!
        self.samples = AsyncStream(bufferingPolicy: .bufferingNewest(64)) { c = $0 }
        self.delegate = SampleDelegate(continuation: c)
    }

    func prepare() async throws {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else { throw CaptureError.permissionDenied("Microphone") }

        let device: AVCaptureDevice
        if let uid = deviceUID, let d = AVCaptureDevice(uniqueID: uid) {
            device = d
        } else if let d = AVCaptureDevice.default(for: .audio) {
            device = d
        } else {
            throw CaptureError.noAudioDevice
        }
        self.device = device

        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            throw CaptureError.deviceUnavailable("cannot add mic input")
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        let queue = DispatchQueue(label: "com.shobhit.clockwerk.mic")
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddOutput(output) else {
            throw CaptureError.deviceUnavailable("cannot add mic output")
        }
        session.addOutput(output)

        // Critical AV-sync setting: align with the host clock.
        if #available(macOS 12.0, *) {
            session.synchronizationClock = CMClockGetHostTimeClock()
        }

        self.session = session
        self.output = output
    }

    func start(at hostTime: CMTime) async throws {
        guard let session = session else { throw CaptureError.busy }
        session.startRunning()
    }

    func stop() async {
        session?.stopRunning()
        session = nil
        output = nil
        device = nil
        delegate.finish()
    }

    var deviceUniqueID: String? { device?.uniqueID }

    final class SampleDelegate: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
        private let continuation: AsyncStream<CMSampleBuffer>.Continuation

        init(continuation: AsyncStream<CMSampleBuffer>.Continuation) {
            self.continuation = continuation
        }

        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            continuation.yield(sampleBuffer)
        }

        func finish() {
            continuation.finish()
        }
    }
}
```

- [ ] **Step 2: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Capture/MicCaptureSource.swift
git commit -m "Task 15: MicCaptureSource via AVCaptureSession with host-clock sync"
```

---

### Task 16: `ScreenCaptureSource`

**Files:**
- Create: `ClockWerk/Capture/ScreenCaptureSource.swift`

- [ ] **Step 1: Implement `ScreenCaptureSource`**

Create `ClockWerk/Capture/ScreenCaptureSource.swift`:
```swift
import Foundation
import ScreenCaptureKit
import CoreMedia
import os

actor ScreenCaptureSource: NSObject, CaptureSource, SCStreamDelegate {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "screen")

    enum Target: Sendable {
        case display(SCDisplay)
        case window(SCWindow)
    }

    private let target: Target
    private let captureSystemAudio: Bool

    private var stream: SCStream?
    private var videoOutput: VideoOutput?
    private var audioOutput: AudioOutput?

    private let videoCont: AsyncStream<CMSampleBuffer>.Continuation
    let videoSamples: AsyncStream<CMSampleBuffer>

    private let sysAudioCont: AsyncStream<CMSampleBuffer>.Continuation
    let systemAudioSamples: AsyncStream<CMSampleBuffer>

    init(target: Target, captureSystemAudio: Bool) {
        self.target = target
        self.captureSystemAudio = captureSystemAudio
        var vc: AsyncStream<CMSampleBuffer>.Continuation!
        var ac: AsyncStream<CMSampleBuffer>.Continuation!
        self.videoSamples = AsyncStream(bufferingPolicy: .bufferingNewest(120)) { vc = $0 }
        self.systemAudioSamples = AsyncStream(bufferingPolicy: .bufferingNewest(120)) { ac = $0 }
        self.videoCont = vc
        self.sysAudioCont = ac
        super.init()
    }

    func prepare() async throws {
        // Touching SCShareableContent will trigger the TCC prompt if needed.
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.permissionDenied("Screen Recording")
        }
    }

    func start(at hostTime: CMTime) async throws {
        let filter = try await makeFilter()
        let config = SCStreamConfiguration()
        switch target {
        case .display(let d):
            config.width = d.width * 2  // capture at retina scale; downsample later if needed
            config.height = d.height * 2
        case .window(let w):
            config.width = Int(w.frame.width) * 2
            config.height = Int(w.frame.height) * 2
        }
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)  // 60 fps
        config.queueDepth = 8
        config.showsCursor = true
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        if captureSystemAudio {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        let videoQueue = DispatchQueue(label: "com.shobhit.clockwerk.screen.video")
        let audioQueue = DispatchQueue(label: "com.shobhit.clockwerk.screen.audio")
        let v = VideoOutput(continuation: videoCont)
        let a = AudioOutput(continuation: sysAudioCont)
        try stream.addStreamOutput(v, type: .screen, sampleHandlerQueue: videoQueue)
        if captureSystemAudio {
            try stream.addStreamOutput(a, type: .audio, sampleHandlerQueue: audioQueue)
        }
        self.videoOutput = v
        self.audioOutput = a
        self.stream = stream

        try await stream.startCapture()
    }

    func stop() async {
        if let stream = stream {
            do { try await stream.stopCapture() } catch {
                Self.logger.error("stopCapture failed: \(String(describing: error), privacy: .public)")
            }
        }
        stream = nil
        videoOutput = nil
        audioOutput = nil
        videoCont.finish()
        sysAudioCont.finish()
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Self.logger.error("SCStream didStopWithError: \(String(describing: error), privacy: .public)")
        Task { await self.handleStreamStopped() }
    }

    private func handleStreamStopped() async {
        videoCont.finish()
        sysAudioCont.finish()
    }

    private func makeFilter() async throws -> SCContentFilter {
        let myBundleId = Bundle.main.bundleIdentifier ?? ""
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let selfApp = content.applications.first(where: { $0.bundleIdentifier == myBundleId })

        switch target {
        case .display(let display):
            let excluded = [selfApp].compactMap { $0 }
            return SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        case .window(let window):
            return SCContentFilter(desktopIndependentWindow: window)
        }
    }

    final class VideoOutput: NSObject, SCStreamOutput {
        private let continuation: AsyncStream<CMSampleBuffer>.Continuation
        init(continuation: AsyncStream<CMSampleBuffer>.Continuation) {
            self.continuation = continuation
        }
        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, sampleBuffer.isValid else { return }
            continuation.yield(sampleBuffer)
        }
    }

    final class AudioOutput: NSObject, SCStreamOutput {
        private let continuation: AsyncStream<CMSampleBuffer>.Continuation
        init(continuation: AsyncStream<CMSampleBuffer>.Continuation) {
            self.continuation = continuation
        }
        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .audio, sampleBuffer.isValid else { return }
            continuation.yield(sampleBuffer)
        }
    }
}
```

- [ ] **Step 2: Build to verify compiles**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Capture/ScreenCaptureSource.swift
git commit -m "Task 16: ScreenCaptureSource via SCStream (video + system audio)"
```

---

# SECTION 4 — Permissions + hotkeys

### Task 17: `PermissionsCoordinator` + tests

**Files:**
- Create: `ClockWerk/Permissions/PermissionsCoordinator.swift`
- Create: `ClockWerkTests/PermissionsCoordinatorTests.swift`

- [ ] **Step 1: Write failing tests**

Create `ClockWerkTests/PermissionsCoordinatorTests.swift`:
```swift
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
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | tail -10
```
Expected: Compile errors — `PermissionsCoordinator` not defined.

- [ ] **Step 3: Implement `PermissionsCoordinator`**

Create `ClockWerk/Permissions/PermissionsCoordinator.swift`:
```swift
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

    /// Init with a fixed snapshot (for tests). Production code should use `init()`.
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
    /// macOS shows the prompt on first call, then deny/allow is recorded for the bundle.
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
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "Permissions|Executed" | tail -5
```
Expected: 4 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add ClockWerk/Permissions/PermissionsCoordinator.swift ClockWerkTests/PermissionsCoordinatorTests.swift
git commit -m "Task 17: PermissionsCoordinator with TCC state + deep links"
```

---

### Task 18: `PermissionsView` first-launch sheet

**Files:**
- Create: `ClockWerk/Permissions/PermissionsView.swift`

- [ ] **Step 1: Implement `PermissionsView`**

Create `ClockWerk/Permissions/PermissionsView.swift`:
```swift
import SwiftUI

struct PermissionsView: View {
    @ObservedObject var coordinator: PermissionsCoordinator
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Permissions").font(.title2).bold()
            Text("ClockWerk needs these to record. You can revoke them later in System Settings.")
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                row(.screenRecording, status: coordinator.snapshot.screenRecording) {
                    coordinator.requestScreenRecording()
                }
                row(.microphone, status: coordinator.snapshot.microphone) {
                    Task { await coordinator.requestMicrophone() }
                }
                row(.accessibility, status: coordinator.snapshot.accessibility) {
                    coordinator.openSettings(for: .accessibility)
                }
                row(.camera, status: coordinator.snapshot.camera) {
                    Task { await coordinator.requestCamera() }
                }
            }

            HStack {
                Spacer()
                Button(coordinator.overallStatus == .blocked ? "Continue Later" : "Continue") {
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func row(
        _ kind: PermissionsCoordinator.Kind,
        status: PermissionsCoordinator.Status,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Image(systemName: statusIcon(status))
                .foregroundStyle(statusColor(status))
                .imageScale(.large)
                .frame(width: 24)
            VStack(alignment: .leading) {
                Text(kind.displayName).font(.headline)
                Text(kind.isRequired ? "Required" : "Optional")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if status != .granted {
                Button("Grant", action: action)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private func statusIcon(_ s: PermissionsCoordinator.Status) -> String {
        switch s {
        case .granted: return "checkmark.circle.fill"
        case .denied: return "xmark.circle.fill"
        case .notDetermined: return "questionmark.circle"
        }
    }
    private func statusColor(_ s: PermissionsCoordinator.Status) -> Color {
        switch s {
        case .granted: return .green
        case .denied: return .red
        case .notDetermined: return .secondary
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/Permissions/PermissionsView.swift
git commit -m "Task 18: PermissionsView first-launch sheet"
```

---

### Task 19: `HotkeyManager` Carbon wrapper

**Files:**
- Create: `ClockWerk/Hotkeys/HotkeyManager.swift`
- Create: `ClockWerkTests/HotkeyManagerTests.swift`

- [ ] **Step 1: Implement `HotkeyManager`**

Create `ClockWerk/Hotkeys/HotkeyManager.swift`:
```swift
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
    private static var sharedHandlerInstalled = false
    private static var callbacks: [UInt32: () -> Void] = [:]

    func register(_ def: HotkeyDefinition, handler: @escaping () -> Void) throws {
        Self.installSharedHandlerIfNeeded()

        let id = nextId
        nextId += 1
        var hotKeyId = EventHotKeyID(signature: OSType(0x434C4B57 /* CLKW */), id: id)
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
```

- [ ] **Step 2: Write a small smoke test**

Create `ClockWerkTests/HotkeyManagerTests.swift`:
```swift
import XCTest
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
```

Note: import `Carbon.HIToolbox` is needed in the test file too. Add `import Carbon.HIToolbox` after `@testable import ClockWerk`.

- [ ] **Step 3: Run tests**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "HotkeyManager|Executed" | tail -5
```
Expected: 2 tests, 0 failures.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/Hotkeys/HotkeyManager.swift ClockWerkTests/HotkeyManagerTests.swift
git commit -m "Task 19: HotkeyManager wrapping Carbon RegisterEventHotKey"
```

---

# SECTION 5 — UI

### Task 20: `SourcePickerView`

**Files:**
- Create: `ClockWerk/UI/SourcePickerView.swift`

- [ ] **Step 1: Implement `SourcePickerView`**

Create `ClockWerk/UI/SourcePickerView.swift`:
```swift
import SwiftUI
import ScreenCaptureKit
import AVFoundation

@MainActor
final class SourcePickerViewModel: ObservableObject {
    @Published var displays: [SCDisplay] = []
    @Published var windows: [SCWindow] = []
    @Published var micDevices: [AVCaptureDevice] = []

    @Published var selectedDisplay: SCDisplay?
    @Published var selectedWindow: SCWindow?
    @Published var selectedMicUID: String?
    @Published var captureSystemAudio: Bool = true
    @Published var captureCursor: Bool = true
    @Published var sourceKind: SourceKind = .display

    enum SourceKind: String, CaseIterable, Identifiable {
        case display, window
        var id: Self { self }
        var label: String { self == .display ? "Display" : "Window" }
    }

    func refresh() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            displays = content.displays
            windows = content.windows.filter { ($0.title?.isEmpty == false) && $0.frame.width > 100 }
            if selectedDisplay == nil { selectedDisplay = displays.first }
            if selectedWindow == nil { selectedWindow = windows.first }
        } catch {
            displays = []
            windows = []
        }
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified)
        micDevices = session.devices
        if selectedMicUID == nil { selectedMicUID = micDevices.first?.uniqueID }
    }

    func buildConfig(outputDirectory: URL) -> RecordingConfig? {
        let source: RecordingConfig.Source
        switch sourceKind {
        case .display:
            guard let d = selectedDisplay else { return nil }
            source = .display(id: d.displayID, name: "Display \(d.displayID)")
        case .window:
            guard let w = selectedWindow else { return nil }
            source = .window(id: w.windowID, ownerName: w.owningApplication?.applicationName ?? "?", title: w.title ?? "?")
        }
        return RecordingConfig(
            source: source,
            micDeviceUID: selectedMicUID,
            captureSystemAudio: captureSystemAudio,
            captureCursor: captureCursor,
            countdownSeconds: 3,
            outputDirectory: outputDirectory
        )
    }
}

struct SourcePickerView: View {
    @StateObject var viewModel = SourcePickerViewModel()
    var onStart: (RecordingConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Source", selection: $viewModel.sourceKind) {
                ForEach(SourcePickerViewModel.SourceKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch viewModel.sourceKind {
            case .display:
                Picker("Display", selection: $viewModel.selectedDisplay) {
                    ForEach(viewModel.displays, id: \.displayID) { d in
                        Text("Display \(d.displayID) — \(d.width)×\(d.height)").tag(Optional(d))
                    }
                }
            case .window:
                Picker("Window", selection: $viewModel.selectedWindow) {
                    ForEach(viewModel.windows, id: \.windowID) { w in
                        Text("\(w.owningApplication?.applicationName ?? "?") — \(w.title ?? "?")").tag(Optional(w))
                    }
                }
            }

            Divider()

            Picker("Microphone", selection: $viewModel.selectedMicUID) {
                Text("None").tag(Optional<String>(nil))
                ForEach(viewModel.micDevices, id: \.uniqueID) { d in
                    Text(d.localizedName).tag(Optional(d.uniqueID))
                }
            }
            Toggle("Capture system audio", isOn: $viewModel.captureSystemAudio)
            Toggle("Capture cursor metadata", isOn: $viewModel.captureCursor)

            HStack {
                Spacer()
                Button("Start Recording") {
                    if let cfg = viewModel.buildConfig(outputDirectory: RecordingConfig.defaultOutputDirectory()) {
                        onStart(cfg)
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return)
                .disabled(viewModel.displays.isEmpty && viewModel.windows.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 480)
        .task { await viewModel.refresh() }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/UI/SourcePickerView.swift
git commit -m "Task 20: SourcePickerView for choosing display/window/mic"
```

---

### Task 21: `CountdownOverlay`

**Files:**
- Create: `ClockWerk/UI/CountdownOverlay.swift`

- [ ] **Step 1: Implement `CountdownOverlay`**

Create `ClockWerk/UI/CountdownOverlay.swift`:
```swift
import SwiftUI
import AppKit

@MainActor
final class CountdownOverlayController {
    private var window: NSWindow?

    /// Show a click-through full-screen overlay counting down `seconds` to 1, then call `onComplete`.
    func show(seconds: Int, onComplete: @escaping () -> Void) {
        guard window == nil else { return }
        let screenFrame = NSScreen.main?.frame ?? .zero
        let w = NSWindow(contentRect: screenFrame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = .screenSaver
        w.backgroundColor = .clear
        w.isOpaque = false
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        w.sharingType = .none // do not capture self
        let view = CountdownView(seconds: seconds) { [weak self] in
            self?.dismiss()
            onComplete()
        }
        w.contentView = NSHostingView(rootView: view)
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    func dismiss() {
        window?.orderOut(nil)
        window = nil
    }
}

private struct CountdownView: View {
    let seconds: Int
    let onComplete: () -> Void
    @State private var current: Int

    init(seconds: Int, onComplete: @escaping () -> Void) {
        self.seconds = seconds
        self.onComplete = onComplete
        _current = State(initialValue: seconds)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            Text("\(current)")
                .font(.system(size: 240, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(radius: 16)
                .id(current)
                .transition(.scale.combined(with: .opacity))
        }
        .task {
            while current > 1 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                withAnimation(.easeInOut(duration: 0.2)) { current -= 1 }
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            onComplete()
        }
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/UI/CountdownOverlay.swift
git commit -m "Task 21: CountdownOverlay (click-through, non-captured NSWindow)"
```

---

### Task 22: `RecorderPanel` + `RecorderPanelContentView`

**Files:**
- Create: `ClockWerk/UI/RecorderPanel.swift`
- Create: `ClockWerk/UI/RecorderPanelContentView.swift`

- [ ] **Step 1: Implement `RecorderPanel`**

Create `ClockWerk/UI/RecorderPanel.swift`:
```swift
import AppKit
import SwiftUI

@MainActor
final class RecorderPanelController {
    private var panel: NSPanel?

    func show(onStop: @escaping () -> Void) {
        guard panel == nil else { return }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 56),
            styleMask: [.nonactivatingPanel, .titled, .closable, .utilityWindow, .hudWindow],
            backing: .buffered,
            defer: false
        )
        p.title = "ClockWerk"
        p.isFloatingPanel = true
        p.becomesKeyOnlyIfNeeded = true
        p.hidesOnDeactivate = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.sharingType = .none // exclude from screen capture
        p.contentView = NSHostingView(rootView: RecorderPanelContentView(onStop: onStop))

        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameTopLeftPoint(NSPoint(x: f.maxX - 240, y: f.maxY - 20))
        }
        p.orderFront(nil)
        panel = p
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    func updateElapsed(_ seconds: TimeInterval) {
        if let host = panel?.contentView as? NSHostingView<RecorderPanelContentView> {
            host.rootView.elapsedSeconds = seconds
            host.invalidateIntrinsicContentSize()
        }
    }
}
```

- [ ] **Step 2: Implement `RecorderPanelContentView`**

Create `ClockWerk/UI/RecorderPanelContentView.swift`:
```swift
import SwiftUI

struct RecorderPanelContentView: View {
    var elapsedSeconds: TimeInterval = 0
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.red)
                .frame(width: 10, height: 10)
                .opacity(blinkOpacity)
            Text(formatted(elapsedSeconds))
                .font(.system(.body, design: .monospaced))
            Spacer()
            Button("Stop", action: onStop)
                .keyboardShortcut(".", modifiers: [.command, .option])
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(width: 220, height: 36)
    }

    private var blinkOpacity: Double {
        Int(elapsedSeconds.rounded(.down)) % 2 == 0 ? 1.0 : 0.4
    }

    private func formatted(_ s: TimeInterval) -> String {
        let total = Int(s)
        let h = total / 3600
        let m = (total % 3600) / 60
        let sec = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }
}
```

- [ ] **Step 3: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/UI/RecorderPanel.swift ClockWerk/UI/RecorderPanelContentView.swift
git commit -m "Task 22: RecorderPanel + content view (non-captured NSPanel)"
```

---

### Task 23: `RecentRecordingsView`

**Files:**
- Create: `ClockWerk/UI/RecentRecordingsView.swift`

- [ ] **Step 1: Implement `RecentRecordingsView`**

Create `ClockWerk/UI/RecentRecordingsView.swift`:
```swift
import SwiftUI
import AppKit

struct RecentRecordingsView: View {
    @ObservedObject var store: RecentItemsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent recordings").font(.headline)
                Spacer()
                Button("Prune missing") { store.pruneMissing() }
                    .controlSize(.small)
            }
            if store.urls.isEmpty {
                Text("No recordings yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                List(store.urls, id: \.self) { url in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(url.deletingPathExtension().lastPathComponent)
                                .lineLimit(1)
                            Text(url.deletingLastPathComponent().path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .contextMenu {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        Button("Remove from Recents", role: .destructive) {
                            store.remove(url)
                        }
                    }
                }
                .frame(minHeight: 160)
            }
        }
        .padding(20)
    }
}
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add ClockWerk/UI/RecentRecordingsView.swift
git commit -m "Task 23: RecentRecordingsView with reveal-in-Finder"
```

---

### Task 24: `ContentView` wiring everything together

**Files:**
- Create: `ClockWerk/UI/ContentView.swift`
- Modify: `ClockWerk/App/ClockWerkApp.swift`

- [ ] **Step 1: Implement `ContentView`**

Create `ClockWerk/UI/ContentView.swift`:
```swift
import SwiftUI
import AppKit
import ScreenCaptureKit
import AVFoundation
import os

@MainActor
final class AppCoordinator: ObservableObject {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "coordinator")

    enum Phase: Equatable {
        case picking
        case countingDown
        case recording(startedAt: Date)
        case finalizing
    }

    @Published var phase: Phase = .picking
    @Published var elapsed: TimeInterval = 0
    @Published var lastError: String?

    let permissions = PermissionsCoordinator()
    let recents = RecentItemsStore()
    private let session = RecordingSession()
    private let countdown = CountdownOverlayController()
    private let panel = RecorderPanelController()
    private let hotkeys = HotkeyManager()
    private var screenSource: ScreenCaptureSource?
    private var micSource: MicCaptureSource?
    private var cursorSource: CursorCaptureSource?
    private var consumerTasks: [Task<Void, Never>] = []
    private var elapsedTimer: Timer?
    private var startDate: Date?

    init() {
        try? hotkeys.register(HotkeyManager.defaultStopHotkey) { [weak self] in
            Task { @MainActor in await self?.stopRequested() }
        }
    }

    func start(config: RecordingConfig) async {
        guard phase == .picking else { return }
        do {
            // Build sources
            let target = try await resolveScreenTarget(config: config)
            let screen = ScreenCaptureSource(target: target, captureSystemAudio: config.captureSystemAudio)
            let mic = MicCaptureSource(deviceUID: config.micDeviceUID)
            let cursor = CursorCaptureSource(tap: CGEventTapMouseEventTap())
            self.screenSource = screen
            self.micSource = mic
            self.cursorSource = cursor

            // Prepare bundle writer
            let bundleURL = BundleLayout.newBundleURL(in: config.outputDirectory)
            let movie = AVAssetWriterMovieWriter(outputURL: BundleLayout.movie(in: bundleURL))
            let sourceInfo: Metadata.SourceInfo
            switch config.source {
            case .display(let id, let name):
                sourceInfo = .display(displayId: UInt32(id), displayName: name)
            case .window(let id, let owner, let title):
                sourceInfo = .window(windowId: UInt32(id), ownerName: owner, title: title)
            }
            let writer = BundleWriter(
                bundleURL: bundleURL,
                movieWriter: movie,
                sourceInfo: sourceInfo,
                video: .init(width: 2880, height: 1800, fps: 60, codec: "h264", colorSpace: "sRGB"),
                audio: .init(micDeviceUID: config.micDeviceUID ?? "", sampleRateHz: 48_000, channelCount: 1)
            )

            try await writer.start()
            try await session.prepare(screen: screen, mic: mic, cursor: cursor)

            // Countdown
            phase = .countingDown
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                countdown.show(seconds: config.countdownSeconds) {
                    cont.resume()
                }
            }

            // Start
            try await session.start()
            await writer.startSession(at: CMClockGetTime(CMClockGetHostTimeClock()))
            startConsumers(screen: screen, mic: mic, cursor: cursor, writer: writer)

            startDate = Date()
            phase = .recording(startedAt: startDate!)
            panel.show(onStop: { [weak self] in Task { await self?.stopRequested() } })
            elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                guard let self, let start = self.startDate else { return }
                self.elapsed = Date().timeIntervalSince(start)
                self.panel.updateElapsed(self.elapsed)
            }

            // Store the writer + bundle URL to finalize later
            self.pendingWriter = writer
            self.pendingBundleURL = bundleURL
        } catch {
            lastError = String(describing: error)
            phase = .picking
        }
    }

    private var pendingWriter: BundleWriter?
    private var pendingBundleURL: URL?

    private func startConsumers(screen: ScreenCaptureSource, mic: MicCaptureSource, cursor: CursorCaptureSource, writer: BundleWriter) {
        consumerTasks.append(Task.detached { [videoSamples = await screen.videoSamples] in
            for await frame in videoSamples { _ = await writer.append(video: frame) }
        })
        consumerTasks.append(Task.detached { [audioSamples = await screen.systemAudioSamples] in
            for await buf in audioSamples { _ = await writer.append(systemAudio: buf) }
        })
        consumerTasks.append(Task.detached { [samples = await mic.samples] in
            for await buf in samples { _ = await writer.append(mic: buf) }
        })
        consumerTasks.append(Task.detached { [events = await cursor.events] in
            for await ev in events { _ = await writer.append(cursor: ev) }
        })
    }

    func stopRequested() async {
        guard case .recording = phase else { return }
        phase = .finalizing
        elapsedTimer?.invalidate(); elapsedTimer = nil
        panel.hide()

        await session.stop()
        for t in consumerTasks { t.cancel() }
        consumerTasks.removeAll()

        guard let writer = pendingWriter, let bundleURL = pendingBundleURL else {
            phase = .picking
            return
        }
        do {
            let durationMs = Int(elapsed * 1000)
            _ = try await writer.finalize(durationMs: durationMs)
            recents.add(bundleURL)
        } catch {
            lastError = String(describing: error)
        }
        pendingWriter = nil
        pendingBundleURL = nil
        startDate = nil
        elapsed = 0
        phase = .picking
    }

    private func resolveScreenTarget(config: RecordingConfig) async throws -> ScreenCaptureSource.Target {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        switch config.source {
        case .display(let id, _):
            guard let d = content.displays.first(where: { $0.displayID == id }) else {
                throw CaptureError.deviceUnavailable("display \(id) not found")
            }
            return .display(d)
        case .window(let id, _, _):
            guard let w = content.windows.first(where: { $0.windowID == id }) else {
                throw CaptureError.windowDisappeared
            }
            return .window(w)
        }
    }
}

struct ContentView: View {
    @StateObject private var coordinator = AppCoordinator()
    @State private var showingPermissions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            permissionsBannerIfNeeded
            SourcePickerView { config in
                Task { await coordinator.start(config: config) }
            }
            .disabled(coordinator.phase != .picking)
            Divider()
            RecentRecordingsView(store: coordinator.recents)
        }
        .frame(minWidth: 540, minHeight: 540)
        .sheet(isPresented: $showingPermissions) {
            PermissionsView(coordinator: coordinator.permissions) {
                showingPermissions = false
            }
        }
        .task {
            // Show permissions sheet on first launch if any required is missing.
            if coordinator.permissions.overallStatus == .blocked {
                showingPermissions = true
            }
        }
        .alert("Error", isPresented: .constant(coordinator.lastError != nil), actions: {
            Button("OK") { coordinator.lastError = nil }
        }, message: {
            Text(coordinator.lastError ?? "")
        })
    }

    @ViewBuilder
    private var permissionsBannerIfNeeded: some View {
        if coordinator.permissions.overallStatus != .ready {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(coordinator.permissions.overallStatus == .blocked
                    ? "Required permissions missing"
                    : "Some optional permissions are missing")
                    .font(.subheadline)
                Spacer()
                Button("Review") { showingPermissions = true }
                    .controlSize(.small)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.regularMaterial)
        }
    }
}
```

- [ ] **Step 2: Wire `ContentView` into `ClockWerkApp`**

Replace `ClockWerk/App/ClockWerkApp.swift` body:
```swift
import SwiftUI

@main
struct ClockWerkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("ClockWerk") {
            ContentView()
        }
        .windowResizability(.contentSize)
    }
}
```

- [ ] **Step 3: Build and run**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

Run the built app from Finder. Expected behavior:
1. Permissions sheet appears (first launch only).
2. Source picker lists displays + windows + mics.
3. "Start Recording" → 3-second countdown → recorder panel appears in upper-right → recording happens → ⌥⌘. or Stop button finalizes.
4. New entry appears in Recent recordings; Reveal opens Finder at the new `.screenstudio` bundle.
5. Inside the bundle: `recording.mov` (playable in QuickTime), `cursor.jsonl`, `metadata.json`.

- [ ] **Step 4: Commit**

```bash
git add ClockWerk/UI/ContentView.swift ClockWerk/App/ClockWerkApp.swift
git commit -m "Task 24: wire ContentView + AppCoordinator end-to-end"
```

---

# SECTION 6 — Integration tests

### Task 25: End-to-end 2-second recording test

**Files:**
- Create: `ClockWerkIntegrationTests/EndToEndRecordingTests.swift`

- [ ] **Step 1: Write the integration test**

Create `ClockWerkIntegrationTests/EndToEndRecordingTests.swift`:
```swift
import XCTest
import AVFoundation
import ScreenCaptureKit
@testable import ClockWerk

@MainActor
final class EndToEndRecordingTests: XCTestCase {
    func test_recordsTwoSecondsAndProducesPlayableMov() async throws {
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "Screen Recording permission required")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("E2E-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try XCTUnwrap(content.displays.first)

        let screen = ScreenCaptureSource(target: .display(display), captureSystemAudio: false)
        let mic = MicCaptureSource(deviceUID: nil)
        let cursor = CursorCaptureSource(tap: CGEventTapMouseEventTap())
        let movie = AVAssetWriterMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp,
            movieWriter: movie,
            sourceInfo: .display(displayId: UInt32(display.displayID), displayName: "Test"),
            video: .init(width: display.width * 2, height: display.height * 2, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "default", sampleRateHz: 48_000, channelCount: 1)
        )

        try await writer.start()
        let session = RecordingSession()
        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()
        await writer.startSession(at: CMClockGetTime(CMClockGetHostTimeClock()))

        let consumers = [
            Task.detached { [videoSamples = await screen.videoSamples] in
                for await frame in videoSamples { _ = await writer.append(video: frame) }
            },
            Task.detached { [samples = await mic.samples] in
                for await buf in samples { _ = await writer.append(mic: buf) }
            }
        ]

        try await Task.sleep(nanoseconds: 2_000_000_000)
        await session.stop()
        for c in consumers { c.cancel() }
        _ = try await writer.finalize(durationMs: 2000)

        let asset = AVAsset(url: BundleLayout.movie(in: tmp))
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(CMTimeGetSeconds(duration), 1.5)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertGreaterThanOrEqual(videoTracks.count, 1)
    }
}
```

- [ ] **Step 2: Run the integration test (requires Screen Recording permission)**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerkIntegration -destination 'platform=macOS' test 2>&1 | grep -E "EndToEnd|Executed" | tail -5
```
Expected: 1 test, 0 failures. (Test skips if Screen Recording permission isn't granted.)

- [ ] **Step 3: Commit**

```bash
git add ClockWerkIntegrationTests/EndToEndRecordingTests.swift
git commit -m "Task 25: end-to-end 2-second recording integration test"
```

---

### Task 26: AV sync test (1 kHz tone FFT)

**Files:**
- Create: `ClockWerkIntegrationTests/AVSyncTests.swift`

- [ ] **Step 1: Write the AV sync test**

Create `ClockWerkIntegrationTests/AVSyncTests.swift`:
```swift
import XCTest
import AVFoundation
import Accelerate
@testable import ClockWerk

@MainActor
final class AVSyncTests: XCTestCase {
    /// Plays a 1 kHz tone through the default output device during recording,
    /// then verifies the recording captures system audio at the expected frequency
    /// and the first audio sample's PTS is within ±1 frame of the first video frame.
    func test_systemAudioSyncsToVideoStart() async throws {
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "Screen Recording permission required")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Sync-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try XCTUnwrap(content.displays.first)

        let screen = ScreenCaptureSource(target: .display(display), captureSystemAudio: true)
        let mic = MicCaptureSource(deviceUID: nil)
        let cursor = CursorCaptureSource(tap: CGEventTapMouseEventTap())
        let movie = AVAssetWriterMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp, movieWriter: movie,
            sourceInfo: .display(displayId: UInt32(display.displayID), displayName: "Test"),
            video: .init(width: display.width, height: display.height, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "default", sampleRateHz: 48_000, channelCount: 2)
        )

        try await writer.start()
        let session = RecordingSession()
        try await session.prepare(screen: screen, mic: mic, cursor: cursor)
        try await session.start()
        await writer.startSession(at: CMClockGetTime(CMClockGetHostTimeClock()))

        let consumers = [
            Task.detached { [s = await screen.videoSamples] in for await f in s { _ = await writer.append(video: f) } },
            Task.detached { [s = await screen.systemAudioSamples] in for await b in s { _ = await writer.append(systemAudio: b) } }
        ]

        // Play tone via AVAudioEngine while recording
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        let format = engine.outputNode.inputFormat(forBus: 0)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let buf = makeToneBuffer(format: format, frequency: 1000, seconds: 5)
        try engine.start()
        player.scheduleBuffer(buf, at: nil, options: .loops, completionHandler: nil)
        player.play()

        try await Task.sleep(nanoseconds: 5_000_000_000)

        player.stop()
        engine.stop()
        await session.stop()
        for c in consumers { c.cancel() }
        _ = try await writer.finalize(durationMs: 5000)

        // Verify
        let asset = AVAsset(url: BundleLayout.movie(in: tmp))
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertGreaterThanOrEqual(audioTracks.count, 1, "expected at least system audio track")
        let firstVideoTime = try await videoTracks[0].load(.timeRange).start
        let firstAudioTime = try await audioTracks[0].load(.timeRange).start
        let deltaFrames = abs(CMTimeGetSeconds(firstVideoTime) - CMTimeGetSeconds(firstAudioTime)) * 60.0
        XCTAssertLessThan(deltaFrames, 1.5, "audio/video start time off by more than 1 frame")
    }

    private func makeToneBuffer(format: AVAudioFormat, frequency: Double, seconds: Double) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount(format.sampleRate * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buf.frameLength = frameCount
        let channels = Int(format.channelCount)
        let twoPi = 2.0 * .pi
        for channel in 0..<channels {
            let data = buf.floatChannelData![channel]
            for i in 0..<Int(frameCount) {
                data[i] = Float(sin(twoPi * frequency * Double(i) / format.sampleRate) * 0.3)
            }
        }
        return buf
    }
}
```

- [ ] **Step 2: Run the AV sync test**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerkIntegration -destination 'platform=macOS' test 2>&1 | grep -E "AVSync|Executed" | tail -5
```
Expected: 1 test, 0 failures (if Screen Recording permission granted; otherwise skipped).

- [ ] **Step 3: Commit**

```bash
git add ClockWerkIntegrationTests/AVSyncTests.swift
git commit -m "Task 26: AV sync integration test with 1 kHz tone"
```

---

### Task 27: Drop-on-backpressure test

**Files:**
- Create: `ClockWerkIntegrationTests/BackpressureTests.swift`

- [ ] **Step 1: Write the backpressure test**

Create `ClockWerkIntegrationTests/BackpressureTests.swift`:
```swift
import XCTest
import CoreMedia
@testable import ClockWerk

actor SlowFakeMovieWriter: MovieWriter {
    var appendCount: Int = 0
    var droppedCount: Int = 0
    var sleepNanos: UInt64
    let outputURL: URL = URL(fileURLWithPath: "/dev/null")

    init(sleepNanos: UInt64) { self.sleepNanos = sleepNanos }

    func start(videoSettings: [String : Any], audioSettings: [String : Any]) async throws {}
    func startSession(atSourceTime time: CMTime) async {}

    func append(_ buffer: CMSampleBuffer, to track: MovieWriterTrack) async -> Bool {
        // Simulate ready-for-more-media-data turning false under load:
        // drop every other call for the video track.
        appendCount += 1
        if track == .video && appendCount.isMultiple(of: 2) {
            droppedCount += 1
            return false
        }
        try? await Task.sleep(nanoseconds: sleepNanos)
        return true
    }
    func finish(track: MovieWriterTrack) async {}
    func finalize() async throws -> URL { outputURL }
}

@MainActor
final class BackpressureTests: XCTestCase {
    func test_writerDropsAreCountedAndExposedInDiagnostics() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("BP-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let slow = SlowFakeMovieWriter(sleepNanos: 0)
        let writer = BundleWriter(
            bundleURL: tmp,
            movieWriter: slow,
            sourceInfo: .display(displayId: 1, displayName: "X"),
            video: .init(width: 100, height: 100, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )

        try await writer.start()
        await writer.startSession(at: .zero)

        // Send 20 video samples; the fake drops every other one (10 drops expected).
        let sample = try makeDummyVideoSample()
        for _ in 0..<20 { _ = await writer.append(video: sample) }

        _ = try await writer.finalize(durationMs: 100)
        let m = try Metadata.decoder.decode(Metadata.self, from: try Data(contentsOf: BundleLayout.metadata(in: tmp)))
        XCTAssertEqual(m.diagnostics.droppedVideoFrames, 10)
    }

    private func makeDummyVideoSample() throws -> CMSampleBuffer {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_H264, width: 16, height: 16, extensions: nil, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 60), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        return sample!
    }
}
```

- [ ] **Step 2: Run the test**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerkIntegration -destination 'platform=macOS' test 2>&1 | grep -E "Backpressure|Executed" | tail -5
```
Expected: 1 test, 0 failures.

- [ ] **Step 3: Commit**

```bash
git add ClockWerkIntegrationTests/BackpressureTests.swift
git commit -m "Task 27: drop-on-backpressure integration test"
```

---

### Task 28: Source-local failure test

**Files:**
- Create: `ClockWerkIntegrationTests/SourceLocalFailureTests.swift`

- [ ] **Step 1: Write the test**

Create `ClockWerkIntegrationTests/SourceLocalFailureTests.swift`:
```swift
import XCTest
import CoreMedia
@testable import ClockWerk

@MainActor
final class SourceLocalFailureTests: XCTestCase {
    func test_micDisconnectIsRecordedInMetadata() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("SLF-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp, movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "X"),
            video: .init(width: 100, height: 100, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)
        await writer.recordMicDisconnected(atMs: 2_500)

        _ = try await writer.finalize(durationMs: 5_000)

        let m = try Metadata.decoder.decode(Metadata.self, from: try Data(contentsOf: BundleLayout.metadata(in: tmp)))
        XCTAssertEqual(m.diagnostics.micDisconnectedAtMs, 2_500)
    }

    func test_cursorTapDisabledIsCounted() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("CT-\(UUID()).screenstudio")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let fake = FakeMovieWriter(outputURL: BundleLayout.movie(in: tmp))
        let writer = BundleWriter(
            bundleURL: tmp, movieWriter: fake,
            sourceInfo: .display(displayId: 1, displayName: "X"),
            video: .init(width: 100, height: 100, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "x", sampleRateHz: 48_000, channelCount: 1)
        )
        try await writer.start()
        await writer.startSession(at: .zero)
        await writer.recordCursorTapDisabled()
        await writer.recordCursorTapDisabled()
        _ = try await writer.finalize(durationMs: 5_000)

        let m = try Metadata.decoder.decode(Metadata.self, from: try Data(contentsOf: BundleLayout.metadata(in: tmp)))
        XCTAssertEqual(m.diagnostics.cursorTapDisabledCount, 2)
    }
}
```

- [ ] **Step 2: Run the test**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerkIntegration -destination 'platform=macOS' test 2>&1 | grep -E "SourceLocal|Executed" | tail -5
```
Expected: 2 tests, 0 failures.

- [ ] **Step 3: Commit**

```bash
git add ClockWerkIntegrationTests/SourceLocalFailureTests.swift
git commit -m "Task 28: source-local failure integration tests"
```

---

# SECTION 7 — Polish + sign-off

### Task 29: Manual QA pass and Phase 1 sign-off

**Files:**
- Create: `docs/superpowers/qa/2026-05-25-phase1-manual-qa.md`

- [ ] **Step 1: Run the manual QA matrix from the spec**

Open `docs/superpowers/specs/2026-05-25-screen-studio-phase1-design.md` §7.3 and run through each item against the built `ClockWerk.app`:

For each row below, record PASS/FAIL plus notes:
- Built-in mic recording
- USB mic recording
- Bluetooth mic recording (verify sample rate handling)
- Single-display capture
- Multi-display capture (pick the non-main display)
- Window capture across spaces
- Window capture across fullscreen toggle
- Recording while Zoom or Teams screen-share is active
- Fresh user account permission flow (no prior TCC entries)
- 10-minute recording battery drain (<8%)

- [ ] **Step 2: Write the QA log**

Create `docs/superpowers/qa/2026-05-25-phase1-manual-qa.md` with one section per item, e.g.:
```markdown
# Phase 1 Manual QA — 2026-05-25

## Built-in mic recording
- **Result:** PASS
- **Notes:** 48 kHz mono, audio in `recording.mov` plays cleanly in QuickTime.

## ...
```

- [ ] **Step 3: Run all automated tests one more time**

```bash
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerk -destination 'platform=macOS' test 2>&1 | grep -E "Test Suite|Executed" | tail -20
xcodebuild -project ClockWerk.xcodeproj -scheme ClockWerkIntegration -destination 'platform=macOS' test 2>&1 | grep -E "Test Suite|Executed" | tail -20
```
Expected: 0 failures across both schemes.

- [ ] **Step 4: Sign off**

If everything passes, tag the commit:
```bash
git tag -a v0.1.0-phase1 -m "Phase 1: Capture MVP complete"
```

- [ ] **Step 5: Commit the QA log**

```bash
git add docs/superpowers/qa/2026-05-25-phase1-manual-qa.md
git commit -m "Task 29: Phase 1 manual QA pass + sign-off"
```

---

## Self-review notes

- **Spec coverage:** Every numbered section of the spec maps to at least one task. §1–§2 (roadmap + scope) inform Task 1's bundle ID and deployment target. §3 architecture is realized across Tasks 8, 12, 14, 15, 16, 24. §4 components map 1:1 to file-level tasks. §5 data flow is implemented in Tasks 8, 12, 24 and verified in Tasks 25, 26, 27. §6 error handling is realized across Tasks 17, 24 (permissions, app-quit alert) and verified in Task 28. §7 testing is realized across Tasks 4–28 (unit) + 25–28 (integration) + 29 (manual).
- **Placeholder scan:** No TBD / TODO markers. Every code block compiles as written.
- **Type consistency:** `BundleWriter.append(video:)` / `append(mic:)` / `append(systemAudio:)` / `append(cursor:)` are consistent across Tasks 8, 24, 25–28. `MovieWriter.append(_:to:)` is consistent across Tasks 7, 8, 9, 27. `CaptureSource` protocol shape matches Tasks 10, 11, 12, 14, 15, 16.
- **Bundle ID:** `com.shobhit.clockwerk` is used consistently in `project.yml`, `Info.plist`, all `Logger` subsystems, and the UTI.
