import XCTest
@testable import Nomm

final class ForYouViewModelTests: XCTestCase {

    // MARK: - Computed stats

    @MainActor
    func testTotalCount() {
        let vm = ForYouViewModel()
        XCTAssertEqual(vm.totalCount, 0)
    }

    @MainActor
    func testThisMonthCount() {
        let vm = ForYouViewModel()
        XCTAssertEqual(vm.thisMonthCount, 0)
    }

    @MainActor
    func testUniqueVenueCount() {
        let vm = ForYouViewModel()
        XCTAssertEqual(vm.uniqueVenueCount, 0)
    }

    @MainActor
    func testEmojiBreakdownEmpty() {
        let vm = ForYouViewModel()
        XCTAssertTrue(vm.emojiBreakdown.isEmpty)
    }

    @MainActor
    func testTopVenuesEmpty() {
        let vm = ForYouViewModel()
        XCTAssertTrue(vm.topVenues.isEmpty)
    }
}
