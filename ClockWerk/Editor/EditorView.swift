import SwiftUI
import Metal
import CoreMedia
import CoreVideo

// CVPixelBuffer is backed by IOSurface and is safe to pass across isolation boundaries;
// extend it to @unchecked Sendable so Swift 6 concurrency accepts actor→@MainActor transfers.
extension CVBuffer: @unchecked Sendable {}

@MainActor
struct EditorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var playback: PlaybackController
    @State private var currentFrame: CVPixelBuffer?

    var body: some View {
        VStack(spacing: 0) {
            // Title bar
            HStack {
                Text(viewModel.recording.bundleURL.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Export") { /* Plan 2.D */ }
                    .disabled(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            // Main: preview + inspector
            HStack(spacing: 0) {
                ZStack {
                    Color.black
                    MetalPreviewView(device: viewModel.resources.device) { [viewModel, currentFrame] texture, drawableSize in
                        let canvas = Canvas.build(from: viewModel.project, recording: viewModel.recording, videoFrame: currentFrame)
                        viewModel.compositor.render(canvas, time: viewModel.playback.currentTime, into: texture)
                    }
                }
                .frame(minWidth: 600, minHeight: 360)

                Divider()

                InspectorView(viewModel: viewModel)
                    .frame(width: 280)
            }

            Divider()

            // Transport + timeline
            VStack(spacing: 0) {
                TransportControls(playback: viewModel.playback)
                    .padding(.vertical, 8)
                TimelineView(viewModel: viewModel, playback: viewModel.playback)
                    .frame(height: 56)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(minWidth: 980, minHeight: 600)
        .task(id: playback.currentTime) {
            do {
                currentFrame = try await viewModel.frameSource.frame(at: playback.currentTime)
            } catch { }
        }
    }
}
