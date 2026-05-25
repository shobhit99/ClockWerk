import Foundation
@preconcurrency import ScreenCaptureKit
import CoreMedia
import CoreGraphics
import os

actor ScreenCaptureSource: NSObject, CaptureSource {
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

    nonisolated private let videoCont: AsyncStream<CMSampleBuffer>.Continuation
    nonisolated let videoSamples: AsyncStream<CMSampleBuffer>

    nonisolated private let sysAudioCont: AsyncStream<CMSampleBuffer>.Continuation
    nonisolated let systemAudioSamples: AsyncStream<CMSampleBuffer>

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
            // SCDisplay.width / .height are already in pixels.
            config.width = d.width
            config.height = d.height
        case .window(let w):
            // SCWindow.frame is in points; multiply by backing scale for pixels.
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            config.width = max(Int(w.frame.width * scale), 64)
            config.height = max(Int(w.frame.height * scale), 64)
        }
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 8
        config.showsCursor = true
        // Native format for H.264 / HEVC hardware encoder — avoids the implicit
        // BGRA → YUV conversion that was choking the encoder with -16122.
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        config.colorSpaceName = CGColorSpace.sRGB
        if captureSystemAudio {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: StreamDelegate(owner: self))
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

    fileprivate func handleStreamStopped() {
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

    // MARK: - Output classes

    final class VideoOutput: NSObject, SCStreamOutput, @unchecked Sendable {
        private let continuation: AsyncStream<CMSampleBuffer>.Continuation
        init(continuation: AsyncStream<CMSampleBuffer>.Continuation) {
            self.continuation = continuation
        }
        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, sampleBuffer.isValid else { return }

            // SCStream attaches frame info; only "complete" frames have valid pixel data.
            // Idle / blank / suspended / started frames carry garbage that crashes the H.264 encoder.
            guard let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let attachments = attachmentsArray.first,
                  let statusRaw = attachments[.status] as? Int,
                  let status = SCFrameStatus(rawValue: statusRaw),
                  status == .complete else {
                return
            }
            continuation.yield(sampleBuffer)
        }
    }

    final class AudioOutput: NSObject, SCStreamOutput, @unchecked Sendable {
        private let continuation: AsyncStream<CMSampleBuffer>.Continuation
        init(continuation: AsyncStream<CMSampleBuffer>.Continuation) {
            self.continuation = continuation
        }
        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .audio, sampleBuffer.isValid else { return }
            continuation.yield(sampleBuffer)
        }
    }

    // SCStreamDelegate has to be a non-actor since SC calls it from arbitrary queues.
    final class StreamDelegate: NSObject, SCStreamDelegate, @unchecked Sendable {
        weak var owner: ScreenCaptureSource?
        init(owner: ScreenCaptureSource) { self.owner = owner }
        func stream(_ stream: SCStream, didStopWithError error: Error) {
            ScreenCaptureSource.logger.error("SCStream didStopWithError: \(String(describing: error), privacy: .public)")
            Task { [owner] in await owner?.handleStreamStopped() }
        }
    }
}
