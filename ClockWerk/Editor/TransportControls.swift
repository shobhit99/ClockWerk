import SwiftUI

@MainActor
struct TransportControls: View {
    @ObservedObject var playback: PlaybackController
    var body: some View {
        Text("Transport").font(.caption).foregroundStyle(.secondary)
    }
}
