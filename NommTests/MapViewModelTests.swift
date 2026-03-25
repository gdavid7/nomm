import XCTest
import CoreLocation
@testable import Nomm

final class MapViewModelTests: XCTestCase {

    // MARK: - Helpers

    private func makeCapture(
        venueId: UUID = UUID(),
        userId: UUID = UUID(),
        username: String = "user",
        emojiRating: String? = "3",
        latitude: Double = 47.6,
        longitude: Double = -122.3,
        venueName: String = "Test Venue",
        groupIds: [UUID] = [],
        visitedAt: Date = Date()
    ) -> LocalCapture {
        LocalCapture(
            id: UUID(), venueId: venueId, userId: userId,
            username: username, avatarUrl: nil, emojiRating: emojiRating,
            note: nil, photoUrl: nil, visitedAt: visitedAt,
            groupIds: groupIds, groupColor: "FF6B35", groupName: "Group",
            latitude: latitude, longitude: longitude, venueName: venueName
        )
    }

    // MARK: - Social annotations

    @MainActor
    func testSocialAnnotationsGroupsByVenue() {
        let vm = MapViewModel()
        let venueId = UUID()
        let captures = [
            makeCapture(venueId: venueId, username: "alice"),
            makeCapture(venueId: venueId, username: "bob"),
        ]

        let annotations = vm.socialAnnotations(captures: captures, userLocation: nil)

        XCTAssertEqual(annotations.count, 1)
        XCTAssertEqual(annotations.first?.pins.count, 2)
    }

    @MainActor
    func testSocialAnnotationsMultipleVenues() {
        let vm = MapViewModel()
        let captures = [
            makeCapture(venueId: UUID(), venueName: "A"),
            makeCapture(venueId: UUID(), venueName: "B"),
            makeCapture(venueId: UUID(), venueName: "C"),
        ]

        let annotations = vm.socialAnnotations(captures: captures, userLocation: nil)

        XCTAssertEqual(annotations.count, 3)
    }

    @MainActor
    func testSocialAnnotationsEmptyCaptures() {
        let vm = MapViewModel()
        let annotations = vm.socialAnnotations(captures: [], userLocation: nil)
        XCTAssertTrue(annotations.isEmpty)
    }

    @MainActor
    func testSocialAnnotationsGroupFilter() {
        let vm = MapViewModel()
        let groupA = UUID()
        let groupB = UUID()
        let captures = [
            makeCapture(venueName: "GroupA Venue", groupIds: [groupA]),
            makeCapture(venueName: "GroupB Venue", groupIds: [groupB]),
            makeCapture(venueName: "Both Venue", groupIds: [groupA, groupB]),
        ]

        // No filter → all venues
        let allAnnotations = vm.socialAnnotations(captures: captures, userLocation: nil)
        XCTAssertEqual(allAnnotations.count, 3)

        // Filter to groupA
        vm.selectedGroupId = groupA
        let filteredAnnotations = vm.socialAnnotations(captures: captures, userLocation: nil)
        XCTAssertEqual(filteredAnnotations.count, 2) // GroupA Venue + Both Venue
    }

    @MainActor
    func testSocialAnnotationsLimitTo150() {
        let vm = MapViewModel()
        let userLoc = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        let captures = (0..<200).map { i in
            makeCapture(
                venueId: UUID(),
                latitude: 47.6 + Double(i) * 0.001,
                longitude: -122.3,
                venueName: "Venue \(i)"
            )
        }

        let annotations = vm.socialAnnotations(captures: captures, userLocation: userLoc)

        XCTAssertEqual(annotations.count, 150)
    }

    // MARK: - POI annotation matching

    @MainActor
    func testAnnotationForPOIMatchesNearby() {
        let vm = MapViewModel()
        let coord = CLLocationCoordinate2D(latitude: 47.6062, longitude: -122.3321)
        let captures = [
            makeCapture(
                latitude: 47.6063,
                longitude: -122.3322,
                venueName: "Pike Place Market"
            )
        ]

        let annotation = vm.annotationForPOI(
            coord: coord,
            name: "Pike Place Market",
            allCaptures: captures
        )

        XCTAssertEqual(annotation.pins.count, 1)
        XCTAssertEqual(annotation.venueName, "Pike Place Market")
    }

    @MainActor
    func testAnnotationForPOINoMatch() {
        let vm = MapViewModel()
        let coord = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        let captures = [
            makeCapture(latitude: 48.0, longitude: -123.0, venueName: "Far Away")
        ]

        let annotation = vm.annotationForPOI(
            coord: coord,
            name: "Near Place",
            allCaptures: captures
        )

        XCTAssertTrue(annotation.pins.isEmpty)
    }

    // MARK: - Discovery pins filtering

    @MainActor
    func testFilteredDiscoveryPinsExcludesNearby() {
        let vm = MapViewModel()
        let coord = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        vm.discoveryPins = [
            DiscoveryPin(venueId: UUID(), venueName: "Popular Spot",
                        coordinate: coord, captureCount: 5),
        ]

        // Social pin at same location
        let socialPins = [
            AnnotatedVenuePin(
                id: "s_test",
                coordinate: coord,
                venueName: "Popular Spot",
                venueAddress: nil,
                pins: [],
                photoUrl: nil
            )
        ]

        let filtered = vm.filteredDiscoveryPins(socialPins: socialPins)
        XCTAssertTrue(filtered.isEmpty, "Discovery pin should be hidden when a social pin is nearby")
    }

    @MainActor
    func testFilteredDiscoveryPinsHiddenWhenGroupFiltered() {
        let vm = MapViewModel()
        vm.selectedGroupId = UUID()  // group filter active
        vm.discoveryPins = [
            DiscoveryPin(venueId: UUID(), venueName: "Popular",
                        coordinate: CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3),
                        captureCount: 5),
        ]

        let filtered = vm.filteredDiscoveryPins(socialPins: [])
        XCTAssertTrue(filtered.isEmpty, "Discovery pins should be hidden when group filter is active")
    }

    @MainActor
    func testFilteredDiscoveryPinsShowWhenNoSocialNearby() {
        let vm = MapViewModel()
        vm.discoveryPins = [
            DiscoveryPin(venueId: UUID(), venueName: "Faraway Popular",
                        coordinate: CLLocationCoordinate2D(latitude: 48.0, longitude: -123.0),
                        captureCount: 5),
        ]

        let socialPins = [
            AnnotatedVenuePin(
                id: "s_test",
                coordinate: CLLocationCoordinate2D(latitude: 47.0, longitude: -122.0),
                venueName: "Local Spot",
                venueAddress: nil,
                pins: [],
                photoUrl: nil
            )
        ]

        let filtered = vm.filteredDiscoveryPins(socialPins: socialPins)
        XCTAssertEqual(filtered.count, 1, "Discovery pin should show when no social pin is nearby")
    }
}
