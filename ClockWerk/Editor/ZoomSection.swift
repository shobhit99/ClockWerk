import SwiftUI
import CoreMedia

/// Inspector "Zoom" section. Two states:
///  - No selection: header + (4.C-placeholder for "Add Zoom") + list of all blocks.
///  - Selected: per-block controls (zoom-level slider, focus point display,
///    source label, Delete button).
@MainActor
struct ZoomSection: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Zoom").font(.headline)

            if let selected = viewModel.selectedZoomBlock {
                selectedView(for: selected)
            } else {
                listView
            }
        }
    }

    // MARK: - No selection (list)

    private var listView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                // 4.C will replace this disabled stub with a working "Add Zoom at playhead"
                // button. Leaving it as a non-functional placeholder keeps the inspector
                // layout stable in the meantime.
                Button("Add Zoom at playhead") { /* wired in Plan 4.C */ }
                    .disabled(true)
                    .controlSize(.small)
                Spacer()
                Button("Regenerate") {
                    viewModel.regenerateAutoZoomBlocks()
                }
                .controlSize(.small)
                .help("Wipe and re-run auto-detection of zoom blocks. Manual blocks are kept.")
            }

            if viewModel.project.zoomBlocks.isEmpty {
                Text("No zoom blocks. Auto-detection runs once on first open; this recording had no eligible clicks.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.project.zoomBlocks) { block in
                    blockListRow(for: block)
                }
            }
        }
    }

    @ViewBuilder
    private func blockListRow(for block: ZoomBlock) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(block.source == .auto ? Color.purple : Color.orange)
                .frame(width: 8, height: 8)
            Text(timeRangeText(start: block.startTime, end: block.endTime))
                .font(.caption.monospacedDigit())
            Spacer()
            Text(String(format: "%.1f×", block.zoomLevel))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                viewModel.deleteZoomBlock(block.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.selectedZoomBlockID = block.id
        }
    }

    // MARK: - Selected (controls)

    @ViewBuilder
    private func selectedView(for block: ZoomBlock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(timeRangeText(start: block.startTime, end: block.endTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    viewModel.selectedZoomBlockID = nil
                }.controlSize(.small)
            }

            // Zoom level slider — uses begin/change/end so the whole drag is one undo.
            HStack {
                Text("Level").font(.callout).frame(width: 60, alignment: .leading)
                Slider(value: zoomLevelBinding(for: block),
                       in: 1.0...8.0,
                       onEditingChanged: { editing in
                           if editing { viewModel.beginMutation("Change Zoom Level") }
                           else { viewModel.endMutation() }
                       })
                Text(String(format: "%.1f×", block.zoomLevel))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }

            // Focus point: read-only display (v1). For multi-keyframe blocks
            // shows "auto-tracked" since the focus animates over the block.
            focusPointDisplay(for: block)

            // Source label
            HStack {
                Text("Source").font(.callout).frame(width: 60, alignment: .leading)
                Text(block.source == .auto ? "Auto-detected" : "Manual")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Delete
            Button(role: .destructive) {
                viewModel.deleteZoomBlock(block.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func focusPointDisplay(for block: ZoomBlock) -> some View {
        HStack(alignment: .top) {
            Text("Focus").font(.callout).frame(width: 60, alignment: .leading)
            if block.focusKeyframes.count > 1 {
                Text("Auto-tracked (\(block.focusKeyframes.count) points)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let kf = block.focusKeyframes.first {
                Text(String(format: "X %.2f · Y %.2f", kf.point.x, kf.point.y))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("—").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Bindings

    /// Slider binding routed through `viewModel.change` so live drag updates the
    /// preview frame-by-frame without registering an undo entry per slider tick.
    /// The `beginMutation` / `endMutation` calls in `onEditingChanged` wrap the
    /// whole drag in one undo.
    private func zoomLevelBinding(for block: ZoomBlock) -> Binding<Double> {
        Binding(
            get: {
                // Read through viewModel.project so the slider stays in sync with
                // the source of truth (consistent with ShapeSection/AudioSection).
                viewModel.project.zoomBlocks.first(where: { $0.id == block.id })?.zoomLevel
                    ?? block.zoomLevel
            },
            set: { newValue in
                viewModel.change { project in
                    if let idx = project.zoomBlocks.firstIndex(where: { $0.id == block.id }) {
                        var updated = project.zoomBlocks[idx]
                        updated.zoomLevel = newValue
                        project.zoomBlocks[idx] = updated
                    }
                }
            }
        )
    }

    // MARK: - Formatting

    private func timeRangeText(start: CMTime, end: CMTime) -> String {
        "\(formatSeconds(CMTimeGetSeconds(start))) – \(formatSeconds(CMTimeGetSeconds(end)))"
    }

    private func formatSeconds(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        let hundredths = Int((seconds - Double(total)) * 100)
        return String(format: "%02d:%02d.%02d", mins, secs, hundredths)
    }
}
