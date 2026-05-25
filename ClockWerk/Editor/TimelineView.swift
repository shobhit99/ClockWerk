import SwiftUI

@MainActor
struct TimelineView: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View {
        Rectangle().fill(Color(NSColor.controlBackgroundColor)).cornerRadius(4)
    }
}
