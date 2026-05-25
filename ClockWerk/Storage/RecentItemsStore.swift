import Foundation

@MainActor
final class RecentItemsStore: ObservableObject {
    static let maxCount = 20
    private let defaultsKey = "RecentItems.bookmarks"
    private let defaults: UserDefaults

    @Published private(set) var urls: [URL] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.urls = load()
    }

    func add(_ url: URL) {
        var current = urls.filter { $0 != url }
        current.insert(url, at: 0)
        if current.count > Self.maxCount {
            current = Array(current.prefix(Self.maxCount))
        }
        urls = current
        save()
    }

    func remove(_ url: URL) {
        urls.removeAll { $0 == url }
        save()
    }

    func pruneMissing() {
        urls = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        save()
    }

    private func save() {
        let bookmarks: [Data] = urls.compactMap { url in
            (try? url.bookmarkData(options: .withSecurityScope))
                ?? (try? url.bookmarkData())
        }
        defaults.set(bookmarks, forKey: defaultsKey)
    }

    private func load() -> [URL] {
        guard let arr = defaults.array(forKey: defaultsKey) as? [Data] else { return [] }
        return arr.compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }
}
