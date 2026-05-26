import SwiftUI
import CoreMedia
import AppKit

/// Second timeline track that renders the project's zoom blocks as colored
/// rectangles. Supports tap-to-select, drag-to-move (body), and
/// drag-to-resize (left/right edges).
@MainActor
struct ZoomTrackRow: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var playback: PlaybackController

    /// Visual height of the row. Picked to read clearly next to the 44pt trim
    /// track without dominating it.
    static let height: CGFloat = 32

    private enum DragMode {
        case body
        case leftEdge
        case rightEdge
    }

    /// Per-block drag state. `nil` between drags. Captures (a) the block ID being
    /// dragged, (b) whether we're moving the body or resizing an edge, and
    /// (c) the original startTime/endTime so we can compute deltas without
    /// accumulating floating-point drift.
    @State private var activeDrag: (id: UUID, mode: DragMode, originalStart: CMTime, originalEnd: CMTime)?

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

                // Zoom blocks — tap to select, drag to move
                ForEach(viewModel.project.zoomBlocks) { block in
                    let blockFraction = fractionFor(block.startTime, duration: durationSeconds)
                    let blockWidth = max(0, (fractionFor(block.endTime, duration: durationSeconds) - blockFraction) * width)
                    blockView(for: block,
                              blockWidth: blockWidth,
                              totalWidth: width,
                              durationSeconds: durationSeconds)
                        .offset(x: blockFraction * width)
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
        .focusable()
        .onKeyPress(.delete) {
            if let id = viewModel.selectedZoomBlockID {
                viewModel.deleteZoomBlock(id)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.deleteForward) {
            if let id = viewModel.selectedZoomBlockID {
                viewModel.deleteZoomBlock(id)
                return .handled
            }
            return .ignored
        }
    }

    /// Composed block view: visual fill + three hit-test zones (left edge, body,
    /// right edge). Each zone has its own pre-typed drag gesture and hover handler,
    /// so the cursor changes are reliable per-zone (no mid-view coordinate math).
    @ViewBuilder
    private func blockView(
        for block: ZoomBlock,
        blockWidth: CGFloat,
        totalWidth: CGFloat,
        durationSeconds: Double
    ) -> some View {
        let edgeWidth: CGFloat = 12
        let hasEdges = blockWidth >= 24
        ZStack(alignment: .leading) {
            blockRectangle(for: block)
                .frame(width: blockWidth, height: Self.height)
                .allowsHitTesting(false) // visuals only; events go to the zones

            if hasEdges {
                HStack(spacing: 0) {
                    hitZone(mode: .leftEdge, block: block, width: edgeWidth, totalWidth: totalWidth, durationSeconds: durationSeconds)
                    hitZone(mode: .body, block: block, width: blockWidth - 2 * edgeWidth, totalWidth: totalWidth, durationSeconds: durationSeconds)
                    hitZone(mode: .rightEdge, block: block, width: edgeWidth, totalWidth: totalWidth, durationSeconds: durationSeconds)
                }
                .frame(width: blockWidth, height: Self.height)
            } else {
                hitZone(mode: .body, block: block, width: blockWidth, totalWidth: totalWidth, durationSeconds: durationSeconds)
            }
        }
        .frame(width: blockWidth, height: Self.height)
    }

    /// Transparent zone that receives hover + drag + tap for one drag mode.
    @ViewBuilder
    private func hitZone(
        mode: DragMode,
        block: ZoomBlock,
        width zoneWidth: CGFloat,
        totalWidth: CGFloat,
        durationSeconds: Double
    ) -> some View {
        Color.clear
            .frame(width: zoneWidth, height: Self.height)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    switch mode {
                    case .leftEdge, .rightEdge: NSCursor.resizeLeftRight.set()
                    case .body:                  NSCursor.arrow.set()
                    }
                } else {
                    NSCursor.arrow.set()
                }
            }
            .onTapGesture {
                viewModel.selectedZoomBlockID = block.id
            }
            .gesture(dragGesture(for: block, mode: mode, width: totalWidth, duration: durationSeconds))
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
            .overlay {
                // Visible resize handles for the selected block. HStack ensures the
                // left and right pills sit symmetrically; allowsHitTesting(false)
                // forwards interactions to the underlying block (so the drag gesture
                // still receives them, not the handle overlay).
                if isSelected {
                    HStack {
                        edgeHandle
                        Spacer(minLength: 0)
                        edgeHandle
                    }
                    .padding(.horizontal, 4)
                    .allowsHitTesting(false)
                }
            }
    }

    private var edgeHandle: some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(Color.white.opacity(0.85))
            .frame(width: 3, height: Self.height - 10)
            .shadow(color: .black.opacity(0.35), radius: 1, y: 0)
    }

    private func fractionFor(_ time: CMTime, duration: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(CMTimeGetSeconds(time) / duration, 0), 1))
    }

    /// Drag gesture for a specific mode (body / leftEdge / rightEdge). The mode is
    /// fixed by which hit-test zone the gesture is attached to, so there's no
    /// runtime location-based mode detection.
    private func dragGesture(
        for block: ZoomBlock,
        mode: DragMode,
        width: CGFloat,
        duration: Double
    ) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                if activeDrag == nil {
                    activeDrag = (block.id, mode, block.startTime, block.endTime)
                    viewModel.selectedZoomBlockID = block.id
                    let actionName: String
                    switch mode {
                    case .body:      actionName = "Move Zoom"
                    case .leftEdge:  actionName = "Resize Zoom Start"
                    case .rightEdge: actionName = "Resize Zoom End"
                    }
                    viewModel.beginMutation(actionName)
                }
                guard let drag = activeDrag, drag.id == block.id else { return }
                guard duration > 0, width > 0 else { return }
                let deltaSeconds = Double(value.translation.width) * duration / Double(width)
                applyDrag(drag: drag, deltaSeconds: deltaSeconds, duration: duration)
            }
            .onEnded { _ in
                if activeDrag != nil {
                    activeDrag = nil
                    viewModel.endMutation()
                }
            }
    }

    /// Apply the current drag delta to `viewModel.project.zoomBlocks` for the block
    /// referenced in `drag`. Pure mutation via `viewModel.change { ... }` so the
    /// preview re-renders live and undo coalesces into one entry via the
    /// surrounding beginMutation/endMutation.
    private func applyDrag(
        drag: (id: UUID, mode: DragMode, originalStart: CMTime, originalEnd: CMTime),
        deltaSeconds: Double,
        duration: Double
    ) {
        let timescale: CMTimeScale = 600
        let deltaTime = CMTime(seconds: deltaSeconds, preferredTimescale: timescale)
        let totalDur = CMTime(seconds: duration, preferredTimescale: timescale)
        let minLength = CMTime(seconds: 0.5, preferredTimescale: timescale)

        viewModel.change { project in
            guard let idx = project.zoomBlocks.firstIndex(where: { $0.id == drag.id }) else { return }
            var b = project.zoomBlocks[idx]
            switch drag.mode {
            case .body:
                // Preserve duration; clamp the whole window to [0, totalDur].
                let blockLen = CMTimeSubtract(drag.originalEnd, drag.originalStart)
                var newStart = CMTimeAdd(drag.originalStart, deltaTime)
                if newStart < .zero { newStart = .zero }
                let maxStart = CMTimeSubtract(totalDur, blockLen)
                if newStart > maxStart { newStart = maxStart }
                b.startTime = newStart
                b.endTime = CMTimeAdd(newStart, blockLen)
            case .leftEdge:
                // Resize from the left: clamp so endTime - newStart ≥ minLength
                // and newStart ≥ 0.
                var newStart = CMTimeAdd(drag.originalStart, deltaTime)
                if newStart < .zero { newStart = .zero }
                let maxStart = CMTimeSubtract(drag.originalEnd, minLength)
                if newStart > maxStart { newStart = maxStart }
                b.startTime = newStart
            case .rightEdge:
                // Resize from the right: clamp so newEnd - startTime ≥ minLength
                // and newEnd ≤ totalDur.
                var newEnd = CMTimeAdd(drag.originalEnd, deltaTime)
                if newEnd > totalDur { newEnd = totalDur }
                let minEnd = CMTimeAdd(drag.originalStart, minLength)
                if newEnd < minEnd { newEnd = minEnd }
                b.endTime = newEnd
            }
            project.zoomBlocks[idx] = b
        }
    }
}
