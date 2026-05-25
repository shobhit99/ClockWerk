import Foundation
import CoreMedia
import AVFoundation
import os

actor BundleWriter {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "writer")

    let bundleURL: URL
    private let movieWriter: any MovieWriter
    private let sourceInfo: Metadata.SourceInfo
    private let video: Metadata.Video
    private var audio: Metadata.Audio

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

    // Per-source audio file writers — created in start(), finalized in finalize().
    private var micFileWriter: (any AudioFileWriting)?
    private var systemAudioFileWriter: (any AudioFileWriting)?

    init(
        bundleURL: URL,
        movieWriter: any MovieWriter,
        sourceInfo: Metadata.SourceInfo,
        video: Metadata.Video,
        audio: Metadata.Audio,
        micFileWriterOverride: (any AudioFileWriting)? = nil,
        systemAudioFileWriterOverride: (any AudioFileWriting)? = nil
    ) {
        self.bundleURL = bundleURL
        self.movieWriter = movieWriter
        self.sourceInfo = sourceInfo
        self.video = video
        self.audio = audio
        self.micFileWriter = micFileWriterOverride
        self.systemAudioFileWriter = systemAudioFileWriterOverride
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
            audioSettings: [:]   // audio is handled by per-source AudioFileWriters
        )

        // Create audio file writers only if no override was injected (tests inject fakes).
        if micFileWriter == nil {
            let mic = AudioFileWriter(outputURL: BundleLayout.micAudio(in: bundleURL))
            try await mic.start()
            micFileWriter = mic
        } else {
            try await micFileWriter?.start()
        }

        if systemAudioFileWriter == nil {
            let sys = AudioFileWriter(outputURL: BundleLayout.systemAudio(in: bundleURL))
            try await sys.start()
            systemAudioFileWriter = sys
        } else {
            try await systemAudioFileWriter?.start()
        }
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
        // Audio is routed exclusively to the per-source AudioFileWriter; it never
        // reaches the movie writer.
        let ok = await micFileWriter?.append(buffer) ?? false
        if !ok { diagnostics.droppedMicBuffers += 1 }
        return ok
    }

    func append(systemAudio buffer: CMSampleBuffer) async -> Bool {
        // Audio is routed exclusively to the per-source AudioFileWriter; it never
        // reaches the movie writer.
        let ok = await systemAudioFileWriter?.append(buffer) ?? false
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

        // Finalize audio writers before writing metadata so we can reflect which
        // files were actually produced in metadata.json.
        do {
            let result = try await micFileWriter?.finalize()
            if case .written = result {
                audio.micFilePresent = true
            }
        } catch {
            Self.logger.error("mic audio finalize failed: \(String(describing: error), privacy: .public)")
        }

        do {
            let result = try await systemAudioFileWriter?.finalize()
            if case .written = result {
                audio.systemAudioFilePresent = true
            }
        } catch {
            Self.logger.error("system audio finalize failed: \(String(describing: error), privacy: .public)")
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

    private func defaultVideoSettings() -> [String: any Sendable] {
        let compression: [String: any Sendable] = [
            AVVideoAverageBitRateKey: 10_000_000,
            AVVideoExpectedSourceFrameRateKey: video.fps,
            AVVideoMaxKeyFrameIntervalKey: video.fps * 2,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
        ]
        return [
            AVVideoCodecKey: AVVideoCodecType.h264.rawValue,
            AVVideoWidthKey: video.width,
            AVVideoHeightKey: video.height,
            AVVideoCompressionPropertiesKey: compression
        ]
    }
}
