import SwiftUI

@MainActor
struct BackgroundSection: View {
    @ObservedObject var viewModel: EditorViewModel
    var body: some View { EmptyView() }
}
