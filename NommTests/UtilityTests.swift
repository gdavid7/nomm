import XCTest
import SwiftUI
import CoreLocation
@testable import Nomm

final class UtilityTests: XCTestCase {

    // MARK: - Color hex parsing

    func testColorFromHex() {
        // Just verify it doesn't crash on valid hex
        let _ = Color(hex: "FF6B35")
        let _ = Color(hex: "000000")
        let _ = Color(hex: "FFFFFF")
        let _ = Color(hex: "#FF6B35")  // with hash prefix
    }

    // MARK: - Relative timestamp

    func testRelativeTimestampJustNow() {
        let now = Date()
        XCTAssertEqual(nommRelativeTimestamp(now), "just now")
    }

    func testRelativeTimestampMinutes() {
        let fiveMinAgo = Date(timeIntervalSinceNow: -300)
        XCTAssertEqual(nommRelativeTimestamp(fiveMinAgo), "5m ago")
    }

    func testRelativeTimestampHours() {
        let twoHoursAgo = Date(timeIntervalSinceNow: -7200)
        XCTAssertEqual(nommRelativeTimestamp(twoHoursAgo), "2h ago")
    }

    func testRelativeTimestampYesterday() {
        let yesterday = Date(timeIntervalSinceNow: -86400)
        XCTAssertEqual(nommRelativeTimestamp(yesterday), "yesterday")
    }

    func testRelativeTimestampDays() {
        let threeDaysAgo = Date(timeIntervalSinceNow: -86400 * 3)
        XCTAssertEqual(nommRelativeTimestamp(threeDaysAgo), "3d ago")
    }

    // MARK: - Coordinate distance

    func testCoordinateDistanceSamePoint() {
        let a = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
        XCTAssertEqual(a.distance(to: a), 0, accuracy: 0.1)
    }

    func testCoordinateDistanceDifferentPoints() {
        let seattle = CLLocationCoordinate2D(latitude: 47.6062, longitude: -122.3321)
        let portland = CLLocationCoordinate2D(latitude: 45.5152, longitude: -122.6784)
        let distance = seattle.distance(to: portland)
        // Roughly 233 km
        XCTAssertEqual(distance, 233_000, accuracy: 5000)
    }

    func testCoordinateDistanceNearby() {
        let a = CLLocationCoordinate2D(latitude: 47.6062, longitude: -122.3321)
        let b = CLLocationCoordinate2D(latitude: 47.6063, longitude: -122.3322)
        let distance = a.distance(to: b)
        // Should be ~15 meters
        XCTAssertLessThan(distance, 50)
    }
}
