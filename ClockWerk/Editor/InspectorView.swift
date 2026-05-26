import SwiftUI

@MainActor
struct InspectorView: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                BackgroundSection(viewModel: viewModel)
                Divider()
                ShapeSection(viewModel: viewModel)
                Divider()
                ZoomSection(viewModel: viewModel)
                Divider()
                AudioSection(viewModel: viewModel)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(NSColor.controlBackgroundColor).opacity(0.4))
    }
}
