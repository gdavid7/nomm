import XCTest
import CoreLocation
@testable import Nomm

final class VenueRecommendationTests: XCTestCase {

    // MARK: - VenueRecommendation model

    func testRecommendationIdentity() {
        let venueId = UUID()
        let rec = VenueRecommendation(
            venueId: venueId,
            venueName: "Test",
            coordinate: CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3),
            address: nil,
            friendCount: 3,
            totalCaptures: 5,
            averageRating: 4.0,
            topEmoji: nil,
            lastVisited: Date(),
            friends: [],
            distance: 500
        )
        XCTAssertEqual(rec.id, venueId)
        XCTAssertEqual(rec.friendCount, 3)
    }

    func testRecommendationFriendVisit() {
        let userId = UUID()
        let visit = VenueRecommendation.FriendVisit(
            userId: userId,
            username: "alice",
            avatarUrl: nil,
            emojiRating: "4",
            visitedAt: Date()
        )
        XCTAssertEqual(visit.id, userId)
        XCTAssertEqual(visit.username, "alice")
    }

    // MARK: - DiscoveryPin

    func testDiscoveryPinIdentity() {
        let venueId = UUID()
        let pin = DiscoveryPin(
            venueId: venueId,
            venueName: "Popular Spot",
            coordinate: CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3),
            captureCount: 10
        )
        XCTAssertEqual(pin.id, venueId)
        XCTAssertEqual(pin.captureCount, 10)
    }
}
