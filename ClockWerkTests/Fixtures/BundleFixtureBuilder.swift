import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
@testable import ClockWerk

/// Builds minimal `.clockwerk` bundle directories on disk for unit tests.
/// Each method returns the bundle URL; the caller is responsible for cleanup.
enum BundleFixtureBuilder {

    /// A fully valid bundle with non-zero recording.mov, metadata.json, cursor.jsonl,
    /// and no edits.json. Returns the bundle URL.
    static func minimalValid(in directory: URL) throws -> URL {
        let bundle = directory.appendingPathComponent("Test-\(UUID()).clockwerk")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)

        // recording.mov — non-zero placeholder bytes
        let movURL = BundleLayout.movie(in: bundle)
        try Data(repeating: 0xFF, count: 1024).write(to: movURL)

        // metadata.json
        let metadata = Metadata(
            schemaVersion: 1,
            appVersion: "0.1.0",
            createdAt: Date(timeIntervalSince1970: 1_716_604_929),
            durationMs: 10_000,
            sourceInfo: .display(displayId: 1, displayName: "Test Display"),
            video: .init(width: 1920, height: 1080, fps: 60, codec: "h264", colorSpace: "sRGB"),
            audio: .init(micDeviceUID: "TestMic", sampleRateHz: 48_000, channelCount: 1),
            diagnostics: .init(droppedVideoFrames: 0, droppedMicBuffers: 0, droppedSystemAudioBuffers: 0, micDisconnectedAtMs: nil, cursorTapDisabledCount: 0)
        )
        let metaURL = BundleLayout.metadata(in: bundle)
        try Metadata.encoder.encode(metadata).write(to: metaURL)

        // cursor.jsonl — two events
        let cursorURL = BundleLayout.cursor(in: bundle)
        let lines = [
            try CursorEvent.move(x: 100, y: 200, t: 0.5).encodeAsJSONLine(),
            try CursorEvent.click(button: .left, x: 100, y: 200, t: 1.0, phase: .down).encodeAsJSONLine()
        ]
        try lines.joined().write(to: cursorURL, atomically: true, encoding: .utf8)

        return bundle
    }

    static func missingMetadata(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        try FileManager.default.removeItem(at: BundleLayout.metadata(in: bundle))
        return bundle
    }

    static func emptyMov(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        try FileManager.default.removeItem(at: BundleLayout.movie(in: bundle))
        try Data().write(to: BundleLayout.movie(in: bundle))
        return bundle
    }

    static func tooNewSchema(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        let metaURL = BundleLayout.metadata(in: bundle)
        var json = try JSONSerialization.jsonObject(with: try Data(contentsOf: metaURL)) as! [String: Any]
        json["schema_version"] = 99
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
        try data.write(to: metaURL)
        return bundle
    }

    static func corruptCursor(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        try "{not json\n\nthis is also broken\n".write(
            to: BundleLayout.cursor(in: bundle), atomically: true, encoding: .utf8)
        return bundle
    }

    /// Like `minimalValid` but replaces the placeholder recording.mov with a real
    /// decodable H.264 video (4 frames, 64×64 pixels, 30 fps). Use this when the test
    /// needs `VideoFrameSource` to actually produce decoded frames.
    static func minimalValidWithRealVideo(in directory: URL) throws -> URL {
        let bundle = try minimalValid(in: directory)
        let movURL = BundleLayout.movie(in: bundle)

        // Remove the placeholder bytes written by minimalValid.
        try FileManager.default.removeItem(at: movURL)

        let writer = try AVAssetWriter(outputURL: movURL, fileType: .mov)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 64,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 100_000,
                AVVideoExpectedSourceFrameRateKey: 30
            ] as [String: Any]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64,
            kCVPixelBufferHeightKey as String: 64
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: pixelAttrs
        )

        guard writer.canAdd(input) else {
            throw NSError(domain: "BundleFixtureBuilder", code: 1, userInfo: [NSLocalizedDescriptionKey: "cannot add video input"])
        }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let frameDuration = CMTime(value: 1, timescale: 30)
        let frameCount = 4

        for i in 0..<frameCount {
            // Poll until ready (synchronous spin — acceptable in test context).
            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.005)
            }
            guard let pool = adaptor.pixelBufferPool else { break }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let frame = pb else { break }

            // Fill with a solid color so each frame is distinct.
            CVPixelBufferLockBaseAddress(frame, [])
            if let base = CVPixelBufferGetBaseAddress(frame) {
                let stride = CVPixelBufferGetBytesPerRow(frame)
                let height = CVPixelBufferGetHeight(frame)
                memset(base, Int32(i * 40), stride * height)
            }
            CVPixelBufferUnlockBaseAddress(frame, [])

            let pts = CMTimeMultiply(frameDuration, multiplier: Int32(i))
            adaptor.append(frame, withPresentationTime: pts)
        }

        input.markAsFinished()
        let finishSemaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { finishSemaphore.signal() }
        finishSemaphore.wait()

        if writer.status == .failed {
            throw writer.error ?? NSError(domain: "BundleFixtureBuilder", code: 2, userInfo: [NSLocalizedDescriptionKey: "writer failed"])
        }

        return bundle
    }
}
