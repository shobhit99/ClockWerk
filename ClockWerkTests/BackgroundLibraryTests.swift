import XCTest
@testable import ClockWerk

final class BackgroundLibraryTests: XCTestCase {

    func test_wallpapers_haveStableUniqueIds() {
        let ids = BackgroundLibrary.wallpapers.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "wallpaper ids must be unique")
        XCTAssertFalse(ids.isEmpty, "expected at least one wallpaper")
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("wallpaper.") }, "ids should be namespaced 'wallpaper.<name>'")
    }

    func test_gradients_haveStableUniqueIds() {
        let ids = BackgroundLibrary.gradients.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "gradient ids must be unique")
        XCTAssertFalse(ids.isEmpty, "expected at least one gradient")
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("gradient.") }, "ids should be namespaced 'gradient.<name>'")
    }

    func test_defaultGradientExists() {
        XCTAssertNotNil(BackgroundLibrary.gradient(by: "gradient.default"),
                        "must contain a 'gradient.default' for Project's default background")
    }

    func test_wallpaperLookup_returnsNilForUnknown() {
        XCTAssertNil(BackgroundLibrary.wallpaper(by: "wallpaper.nonexistent"))
    }

    func test_eachGradientHasAtLeastTwoStops() {
        for g in BackgroundLibrary.gradients {
            XCTAssertGreaterThanOrEqual(g.stops.count, 2, "gradient \(g.id) must have >= 2 stops")
        }
    }
}
