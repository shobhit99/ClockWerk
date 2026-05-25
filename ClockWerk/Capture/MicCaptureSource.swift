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

        // AVCaptureSession.synchronizationClock is read-only (always the host time clock).
        // Sample buffer timestamps are already on the host clock timebase — no override needed.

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

    final class SampleDelegate: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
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
