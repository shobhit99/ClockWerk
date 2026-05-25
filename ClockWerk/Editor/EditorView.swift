import SwiftUI
import Metal
import CoreMedia
import CoreVideo

// CVPixelBuffer is backed by IOSurface and is safe to pass across isolation boundaries;
// extend it to @unchecked Sendable so Swift 6 concurrency accepts actor→@MainActor transfers.
extension CVBuffer: @unchecked Sendable {}

@MainActor
struct EditorView: View {
    let recording: Recording
    let project: Project
    let resources: RenderResources
    let compositor: Compositor
    @ObservedObject var playback: PlaybackController
    let frameSource: VideoFrameSource

    @State private var currentFrame: CVPixelBuffer?

    var body: some View {
        ZStack {
            Color.black
            MetalPreviewView(device: resources.device) { texture, drawableSize in
                let canvas = Canvas.build(from: project, recording: recording, videoFrame: currentFrame)
                compositor.render(canvas, time: playback.currentTime, into: texture)
            }
        }
        .frame(minWidth: 800, minHeight: 480)
        .task(id: playback.currentTime) {
            do {
                let frame = try await frameSource.frame(at: playback.currentTime)
                currentFrame = frame
            } catch {
                // ignore; keep last good frame
            }
        }
    }
}
