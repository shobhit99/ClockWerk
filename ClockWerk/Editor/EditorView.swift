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
    @Environment(\.undoManager) private var undoManager
    @State private var currentFrame: DecodedFrame?
    @State private var isFetchingFrame: Bool = false
    @State private var lastFetchedTime: CMTime = .invalid
    @State private var showingExportSheet = false

    var body: some View {
        VStack(spacing: 0) {
            // Title bar
            HStack {
                Text(viewModel.recording.bundleURL.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Export") { showingExportSheet = true }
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
                        // Render at the frame's actual decoded PTS — not the playhead — so
                        // the camera transform (zoom, focus, motion blur) refers to the same
                        // instant as the source image. Fall back to playback.currentTime only
                        // when no frame has been decoded yet (initial tick before the first
                        // fetch completes).
                        let renderTime = currentFrame?.pts ?? viewModel.playback.currentTime
                        let canvas = Canvas.build(from: viewModel.project, recording: viewModel.recording, videoFrame: currentFrame?.pixelBuffer, atTime: renderTime)
                        viewModel.compositor.render(canvas, time: renderTime, into: texture, synchronous: false)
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
                    .frame(height: 96)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .sheet(isPresented: $showingExportSheet) {
            ExportSheet(viewModel: viewModel)
        }
        .frame(minWidth: 980, minHeight: 600)
        .onAppear {
            viewModel.attachUndoManager(undoManager)
        }
        .onChange(of: undoManager) { _, newValue in
            viewModel.attachUndoManager(newValue)
        }
        .onChange(of: playback.currentTime) { _, newTime in
            Task { await fetchFrameIfIdle(at: newTime) }
        }
        .task {
            // Initial frame
            await fetchFrameIfIdle(at: playback.currentTime)
        }
    }

    /// Serialize frame fetches: skip if one is already in flight. When the in-flight
    /// fetch completes, the loop checks whether the playhead has advanced past the
    /// last fetched time and, if so, kicks off another fetch. Prevents the queue
    /// build-up that happens when the AVAssetReader rebuild is slower than the 60Hz
    /// CADisplayLink tick rate.
    private func fetchFrameIfIdle(at time: CMTime) async {
        guard !isFetchingFrame else { return }
        isFetchingFrame = true
        defer { isFetchingFrame = false }

        // Loop so we always catch up to the latest currentTime when the prior fetch
        // ended on a stale value.
        repeat {
            let target = playback.currentTime
            if target == lastFetchedTime { return }
            lastFetchedTime = target
            if let decoded = try? await viewModel.frameSource.frame(at: target) {
                currentFrame = decoded
            }
        } while playback.currentTime != lastFetchedTime
    }
}
