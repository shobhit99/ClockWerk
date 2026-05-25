import XCTest
@testable import ClockWerk

@MainActor
final class RecentItemsStoreTests: XCTestCase {
    var defaults: UserDefaults!
    var store: RecentItemsStore!

    override func setUp() async throws {
        try await super.setUp()
        defaults = UserDefaults(suiteName: "RecentItemsStoreTests-\(UUID().uuidString)")!
        store = RecentItemsStore(defaults: defaults)
    }

    func test_emptyByDefault() {
        XCTAssertEqual(store.urls, [])
    }

    func test_addPersistsURL() {
        let url = URL(fileURLWithPath: "/tmp/a.screenstudio")
        store.add(url)
        XCTAssertEqual(store.urls, [url])
    }

    func test_addDeduplicatesAndMovesToTop() {
        let a = URL(fileURLWithPath: "/tmp/a.screenstudio")
        let b = URL(fileURLWithPath: "/tmp/b.screenstudio")
        store.add(a)
        store.add(b)
        store.add(a)
        XCTAssertEqual(store.urls, [a, b])
    }

    func test_addEnforcesMaxCount() {
        for i in 0..<25 {
            store.add(URL(fileURLWithPath: "/tmp/\(i).screenstudio"))
        }
        XCTAssertEqual(store.urls.count, RecentItemsStore.maxCount)
        XCTAssertEqual(store.urls.first?.lastPathComponent, "24.screenstudio")
    }

    func test_pruneMissing_removesNonexistent() {
        let real = FileManager.default.temporaryDirectory.appendingPathComponent("real-\(UUID()).screenstudio")
        try! FileManager.default.createDirectory(at: real, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: real) }

        let fake = URL(fileURLWithPath: "/tmp/does-not-exist.screenstudio")
        store.add(fake)
        store.add(real)
        store.pruneMissing()

        XCTAssertEqual(store.urls, [real])
    }
}
