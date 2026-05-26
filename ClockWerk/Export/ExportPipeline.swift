import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import Metal
import VideoToolbox
import os

// AVAssetWriterInput and AVAssetWriterInputPixelBufferAdaptor are not Sendable in AVFoundation
// headers, but the contract here is single-writer ownership across the task group — the video
// task owns videoInput/adaptor exclusively and the audio task owns audioInput exclusively.
// We wrap them to satisfy Swift 6 strict-concurrency.
private final class SendableWriterInput: @unchecked Sendable {
    let input: AVAssetWriterInput
    init(_ input: AVAssetWriterInput) { self.input = input }
}

private final class SendableAdaptor: @unchecked Sendable {
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    init(_ adaptor: AVAssetWriterInputPixelBufferAdaptor) { self.adaptor = adaptor }
}

actor ExportPipeline {
    static let logger = Logger(subsystem: "com.shobhit.clockwerk", category: "export")

    enum ExportError: Error {
        case writerSetupFailed(underlying: Error?)
        case writerFinishFailed(underlying: Error?)
        case cancelled
        case videoRenderFailed(reason: String)
    }

    /// Export the project to MP4. `progress` is called with a value in 0...1.
    /// Throws `ExportError.cancelled` if the task is cancelled.
    static func export(
        project: Project,
        recording: Recording,
        settings: ExportSettings,
        resources: RenderResources,
        compositor: Compositor,
        progress: @escaping @Sendable @MainActor (Double) -> Void
    ) async throws -> URL {

        let outputURL = settings.outputURL
        try? FileManager.default.removeItem(at: outputURL)

        // ---- Writer setup ----

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        } catch {
            throw ExportError.writerSetupFailed(underlying: error)
        }
        writer.shouldOptimizeForNetworkUse = true
        writer.movieTimeScale = 600

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: settings.codec.avFoundationCodecString,
            AVVideoWidthKey: Int(settings.resolution.width),
            AVVideoHeightKey: Int(settings.resolution.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.bitrate,
                AVVideoExpectedSourceFrameRateKey: settings.fps,
                AVVideoMaxKeyFrameIntervalKey: settings.fps * 2,
                AVVideoProfileLevelKey: settings.codec == .h264
                    ? AVVideoProfileLevelH264HighAutoLevel
                    : (kVTProfileLevel_HEVC_Main_AutoLevel as String)
            ] as [String: Any]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(settings.resolution.width),
            kCVPixelBufferHeightKey as String: Int(settings.resolution.height),
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )

        guard writer.canAdd(videoInput) else { throw ExportError.writerSetupFailed(underlying: nil) }
        writer.add(videoInput)

        let audioBundle = settings.includeAudio
            ? try await AudioExportMixer.buildReader(recording: recording, audio: project.audio, trim: project.trim)
            : nil

        var audioInput: AVAssetWriterInput?
        if audioBundle != nil {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = false
            if writer.canAdd(aInput) {
                writer.add(aInput)
                audioInput = aInput
            }
        }

        guard writer.startWriting() else {
            throw ExportError.writerSetupFailed(underlying: writer.error)
        }
        writer.startSession(atSourceTime: .zero)

        let trim = project.trim
        let durationSeconds = CMTimeGetSeconds(trim.duration)
        let totalFrames = max(1, Int((durationSeconds * Double(settings.fps)).rounded()))
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(settings.fps))

        // Wrap non-Sendable AVFoundation objects for Swift 6 task group capture
        let sendableVideoInput = SendableWriterInput(videoInput)
        let sendableAdaptor = SendableAdaptor(pixelBufferAdaptor)

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                // Video render task
                group.addTask {
                    let vInput = sendableVideoInput.input
                    let adaptor = sendableAdaptor.adaptor
                    let frameSource = VideoFrameSource(assetURL: recording.videoURL)
                    var frameIndex = 0

                    while frameIndex < totalFrames {
                        if Task.isCancelled { throw ExportError.cancelled }

                        while !vInput.isReadyForMoreMediaData {
                            try await Task.sleep(nanoseconds: 5_000_000)
                            if Task.isCancelled { throw ExportError.cancelled }
                        }

                        let sourceTime = CMTimeAdd(
                            trim.inTime,
                            CMTimeMultiplyByRatio(frameDuration, multiplier: Int32(frameIndex), divisor: 1)
                        )
                        guard let decoded = try? await frameSource.frame(at: sourceTime) else {
                            frameIndex += 1
                            continue
                        }

                        guard let pool = adaptor.pixelBufferPool else {
                            throw ExportError.videoRenderFailed(reason: "no pixel buffer pool")
                        }
                        var outBuffer: CVPixelBuffer?
                        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outBuffer)
                        guard status == kCVReturnSuccess, let outBuffer = outBuffer else {
                            throw ExportError.videoRenderFailed(reason: "CVPixelBufferPoolCreatePixelBuffer failed: \(status)")
                        }

                        // Build texture and render on MainActor in one hop to avoid
                        // passing non-Sendable MTLTexture across actor boundaries.
                        let renderOK = await MainActor.run { () -> Bool in
                            guard let metalTexture = Self.makeRenderTarget(from: outBuffer, resources: resources) else {
                                return false
                            }
                            let canvas = Canvas.build(from: project, recording: recording, videoFrame: decoded.pixelBuffer, atTime: sourceTime)
                            compositor.render(canvas, time: sourceTime, into: metalTexture)
                            return true
                        }
                        guard renderOK else {
                            throw ExportError.videoRenderFailed(reason: "could not bridge CVPixelBuffer to MTLTexture")
                        }

                        let outputPTS = CMTimeMultiplyByRatio(frameDuration, multiplier: Int32(frameIndex), divisor: 1)
                        if !adaptor.append(outBuffer, withPresentationTime: outputPTS) {
                            Self.logger.error("pixel buffer append failed at frame \(frameIndex)")
                        }

                        frameIndex += 1

                        let p = Double(frameIndex) / Double(totalFrames)
                        await MainActor.run { progress(p) }
                    }
                    vInput.markAsFinished()
                }

                // Audio task (only if we have a reader)
                if let bundle = audioBundle, let aInput = audioInput {
                    let sendableAudioInput = SendableWriterInput(aInput)
                    group.addTask {
                        let aIn = sendableAudioInput.input
                        while true {
                            if Task.isCancelled { throw ExportError.cancelled }
                            while !aIn.isReadyForMoreMediaData {
                                try await Task.sleep(nanoseconds: 5_000_000)
                                if Task.isCancelled { throw ExportError.cancelled }
                            }
                            guard let sample = bundle.output.copyNextSampleBuffer() else { break }
                            let originalPTS = CMSampleBufferGetPresentationTimeStamp(sample)
                            let rebasedPTS = CMTimeSubtract(originalPTS, trim.inTime)
                            var timing = CMSampleTimingInfo(
                                duration: CMSampleBufferGetDuration(sample),
                                presentationTimeStamp: rebasedPTS,
                                decodeTimeStamp: .invalid
                            )
                            var rebased: CMSampleBuffer?
                            CMSampleBufferCreateCopyWithNewTiming(
                                allocator: nil,
                                sampleBuffer: sample,
                                sampleTimingEntryCount: 1,
                                sampleTimingArray: &timing,
                                sampleBufferOut: &rebased
                            )
                            if let rebased = rebased {
                                _ = aIn.append(rebased)
                            } else {
                                _ = aIn.append(sample)
                            }
                        }
                        aIn.markAsFinished()
                        bundle.reader.cancelReading()
                    }
                }

                try await group.waitForAll()
            }
        } catch is CancellationError {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw ExportError.cancelled
        } catch let e as ExportError {
            if case .cancelled = e {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
            }
            throw e
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }

        await writer.finishWriting()
        if writer.status == .failed {
            throw ExportError.writerFinishFailed(underlying: writer.error)
        }
        return outputURL
    }

    @MainActor
    private static func makeRenderTarget(from pixelBuffer: CVPixelBuffer, resources: RenderResources) -> (any MTLTexture)? {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTex: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            resources.textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width, height, 0,
            &cvTex
        )
        guard status == kCVReturnSuccess, let cvTex = cvTex else { return nil }
        return CVMetalTextureGetTexture(cvTex)
    }
}
