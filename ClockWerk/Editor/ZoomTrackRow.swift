import SwiftUI
import CoreMedia

/// Second timeline track that renders the project's zoom blocks as colored
/// rectangles. v1 is read-only here; tap-to-select, drag-to-move, and
/// drag-to-resize get added in subsequent tasks.
@MainActor
struct ZoomTrackRow: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var playback: PlaybackController

    /// Visual height of the row. Picked to read clearly next to the 44pt trim
    /// track without dominating it.
    static let height: CGFloat = 32

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let durationSeconds = CMTimeGetSeconds(viewModel.recording.duration)
            let playheadFraction = fractionFor(playback.currentTime, duration: durationSeconds)

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color.black.opacity(0.35))
                    .frame(height: Self.height)

                // Zoom blocks — tap to select
                ForEach(viewModel.project.zoomBlocks) { block in
                    let blockFraction = fractionFor(block.startTime, duration: durationSeconds)
                    let blockWidth = max(0, (fractionFor(block.endTime, duration: durationSeconds) - blockFraction) * width)
                    blockRectangle(for: block)
                        .frame(width: blockWidth, height: Self.height)
                        .offset(x: blockFraction * width)
                        .onTapGesture {
                            viewModel.selectedZoomBlockID = block.id
                        }
                }

                // Playhead
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: Self.height + 6)
                    .offset(x: playheadFraction * width)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                // Tap on bare track background deselects. SwiftUI delivers this only
                // when no inner .onTapGesture above consumed the event.
                viewModel.selectedZoomBlockID = nil
            }
        }
        .frame(height: Self.height)
    }

    @ViewBuilder
    private func blockRectangle(for block: ZoomBlock) -> some View {
        let isSelected = viewModel.selectedZoomBlockID == block.id
        let fill: Color = block.source == .auto
            ? Color.purple.opacity(isSelected ? 0.85 : 0.55)
            : Color.orange.opacity(isSelected ? 0.85 : 0.55)
        RoundedRectangle(cornerRadius: 4)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.white.opacity(isSelected ? 0.9 : 0.0), lineWidth: 1.5)
            )
    }

    private func fractionFor(_ time: CMTime, duration: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(CMTimeGetSeconds(time) / duration, 0), 1))
    }
}
