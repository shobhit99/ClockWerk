import SwiftUI
import AppKit

struct RecentRecordingsView: View {
    @ObservedObject var store: RecentItemsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent recordings").font(.headline)
                Spacer()
                Button("Prune missing") { store.pruneMissing() }
                    .controlSize(.small)
            }
            if store.urls.isEmpty {
                Text("No recordings yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                List(store.urls, id: \.self) { url in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(url.deletingPathExtension().lastPathComponent)
                                .lineLimit(1)
                            Text(url.deletingLastPathComponent().path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .contextMenu {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        Button("Remove from Recents", role: .destructive) {
                            store.remove(url)
                        }
                    }
                }
                .frame(minHeight: 160)
            }
        }
        .padding(20)
    }
}
