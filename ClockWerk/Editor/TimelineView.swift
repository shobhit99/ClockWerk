import SwiftUI
import CoreMedia

@MainActor
struct TimelineView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var playback: PlaybackController
    @State private var isDragging: Bool = false

    private enum HandleSide { case `in`, out }

    var body: some View {
        VStack(spacing: 8) {
            trimRow
            ZoomTrackRow(viewModel: viewModel, playback: playback)
        }
    }

    private var trimRow: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let durationSeconds = CMTimeGetSeconds(viewModel.recording.duration)
            let inFraction  = fractionFor(viewModel.project.trim.inTime, duration: durationSeconds)
            let outFraction = fractionFor(viewModel.project.trim.outTime, duration: durationSeconds)
            let playheadFraction = fractionFor(playback.currentTime, duration: durationSeconds)

            ZStack(alignment: .leading) {
                // Background track — darker than the system default for better contrast
                Capsule()
                    .fill(Color.black.opacity(0.55))
                    .frame(height: 44)

                // Highlighted (kept) range
                Rectangle()
                    .fill(Color.accentColor.opacity(0.30))
                    .frame(width: max(0, (outFraction - inFraction) * width), height: 44)
                    .offset(x: inFraction * width)

                // Playhead
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2, height: 50)
                    .offset(x: playheadFraction * width)

                // In handle
                handleView()
                    .offset(x: inFraction * width - 6)
                    .gesture(handleDragGesture(side: .in, width: width, duration: durationSeconds))

                // Out handle
                handleView()
                    .offset(x: outFraction * width - 6)
                    .gesture(handleDragGesture(side: .out, width: width, duration: durationSeconds))
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                let frac = min(max(location.x / width, 0), 1)
                let t = CMTime(seconds: frac * durationSeconds, preferredTimescale: 600)
                playback.seek(to: t)
            }
        }
        .frame(height: 56)
    }

    @ViewBuilder
    private func handleView() -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.white)
            .frame(width: 12, height: 56)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    private func handleDragGesture(side: HandleSide, width: CGFloat, duration: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    viewModel.beginMutation(side == .in ? "Trim Start" : "Trim End")
                }
                let frac = min(max(value.location.x / width, 0), 1)
                let t = CMTime(seconds: frac * duration, preferredTimescale: 600)
                viewModel.change { project in
                    var trim = project.trim
                    switch side {
                    case .in:
                        let newIn = min(t, CMTimeSubtract(trim.outTime, CMTime(seconds: 1, preferredTimescale: 600)))
                        trim.inTime = max(.zero, newIn)
                    case .out:
                        let maxOut = CMTime(seconds: duration, preferredTimescale: 600)
                        let newOut = max(t, CMTimeAdd(trim.inTime, CMTime(seconds: 1, preferredTimescale: 600)))
                        trim.outTime = min(maxOut, newOut)
                    }
                    project.trim = trim
                }
                playback.updateTrim(viewModel.project.trim)
            }
            .onEnded { _ in
                if isDragging {
                    isDragging = false
                    viewModel.endMutation()
                }
            }
    }

    private func fractionFor(_ time: CMTime, duration: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(CMTimeGetSeconds(time) / duration, 0), 1))
    }
}
