import XCTest
import CoreLocation
@testable import Nomm

final class ModelTests: XCTestCase {

    // MARK: - UserProfile

    func testUserProfileDecoding() throws {
        let json = """
        {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "username": "testuser",
            "avatar_url": "https://example.com/avatar.jpg",
            "emoji_history": ["🔥", "😍"],
            "created_at": "2024-01-01T00:00:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(UserProfile.self, from: json)

        XCTAssertEqual(profile.username, "testuser")
        XCTAssertEqual(profile.avatarUrl, "https://example.com/avatar.jpg")
        XCTAssertEqual(profile.emojiHistory, ["🔥", "😍"])
    }

    func testUserProfileDecodingMissingEmojiHistory() throws {
        let json = """
        {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "username": "testuser",
            "created_at": "2024-01-01T00:00:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(UserProfile.self, from: json)

        XCTAssertEqual(profile.emojiHistory, [])
    }

    // MARK: - GroupDTO

    func testGroupDTODecoding() throws {
        let json = """
        {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "name": "Interns 2024",
            "color_hex": "FF6B35",
            "invite_code": "NOMM-ABC123",
            "created_by": "660e8400-e29b-41d4-a716-446655440000"
        }
        """.data(using: .utf8)!

        let group = try JSONDecoder().decode(GroupDTO.self, from: json)

        XCTAssertEqual(group.name, "Interns 2024")
        XCTAssertEqual(group.colorHex, "FF6B35")
        XCTAssertEqual(group.inviteCode, "NOMM-ABC123")
        XCTAssertEqual(group.groupType, "private")  // default when missing
    }

    func testGroupDTODecodingWithGroupType() throws {
        let json = """
        {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "name": "UW CS Students",
            "color_hex": "1E88E5",
            "invite_code": "NOMM-UW2024",
            "created_by": null,
            "type": "school"
        }
        """.data(using: .utf8)!

        let group = try JSONDecoder().decode(GroupDTO.self, from: json)

        XCTAssertEqual(group.groupType, "school")
        XCTAssertNil(group.createdBy)
    }

    // MARK: - ReactionDTO

    func testReactionDTODecoding() throws {
        let json = """
        {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "capture_id": "660e8400-e29b-41d4-a716-446655440000",
            "user_id": "770e8400-e29b-41d4-a716-446655440000",
            "emoji": "😍"
        }
        """.data(using: .utf8)!

        let reaction = try JSONDecoder().decode(ReactionDTO.self, from: json)

        XCTAssertEqual(reaction.emoji, "😍")
        XCTAssertEqual(reaction.captureId, UUID(uuidString: "660e8400-e29b-41d4-a716-446655440000"))
    }

    // MARK: - VenueInfo

    func testVenueInfoDefaults() {
        let info = VenueInfo()
        XCTAssertNil(info.photoUrl)
        XCTAssertNil(info.phone)
        XCTAssertNil(info.website)
        XCTAssertNil(info.priceLevel)
        XCTAssertNil(info.isOpenNow)
        XCTAssertTrue(info.weekdayDescriptions.isEmpty)
    }

    // MARK: - OpeningHoursJSON

    func testOpeningHoursDecoding() throws {
        let json = """
        {
            "open_now": true,
            "weekday_descriptions": ["Monday: 9 AM – 10 PM", "Tuesday: 9 AM – 10 PM"]
        }
        """.data(using: .utf8)!

        let hours = try JSONDecoder().decode(OpeningHoursJSON.self, from: json)

        XCTAssertEqual(hours.openNow, true)
        XCTAssertEqual(hours.weekdayDescriptions.count, 2)
    }

    // MARK: - CapturePin from CaptureDTO

    func testCapturePinFromDTO() throws {
        let json = """
        {
            "id": "550e8400-e29b-41d4-a716-446655440000",
            "user_id": "660e8400-e29b-41d4-a716-446655440000",
            "venue_id": "770e8400-e29b-41d4-a716-446655440000",
            "emoji_rating": "4",
            "note": "great vibes",
            "photo_url": "https://example.com/photo.jpg",
            "visited_at": "2024-06-15T12:00:00Z",
            "venue": {
                "id": "770e8400-e29b-41d4-a716-446655440000",
                "name": "Nobu",
                "latitude": 33.6145,
                "longitude": -117.929,
                "address": "123 Main St",
                "photo_url": null
            },
            "user": {
                "id": "660e8400-e29b-41d4-a716-446655440000",
                "username": "jennie",
                "avatar_url": null
            },
            "capture_groups": [
                {"group_id": "880e8400-e29b-41d4-a716-446655440000"}
            ]
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let dto = try decoder.decode(CaptureDTO.self, from: json)
        let pin = CapturePin(dto)

        XCTAssertEqual(pin.venueName, "Nobu")
        XCTAssertEqual(pin.username, "jennie")
        XCTAssertEqual(pin.emojiRating, "4")
        XCTAssertEqual(pin.note, "great vibes")
        XCTAssertEqual(pin.groupIds.count, 1)
        XCTAssertEqual(pin.coordinate.latitude, 33.6145, accuracy: 0.001)
    }

    // MARK: - LocalCapture encoding/decoding round-trip

    func testLocalCaptureRoundTrip() throws {
        let capture = LocalCapture(
            id: UUID(),
            venueId: UUID(),
            userId: UUID(),
            username: "testuser",
            avatarUrl: nil,
            emojiRating: "3",
            note: "decent",
            photoUrl: nil,
            visitedAt: Date(),
            groupIds: [UUID()],
            groupColor: "FF6B35",
            groupName: "Friends",
            latitude: 47.6062,
            longitude: -122.3321,
            venueName: "Pike Place"
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(capture)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(LocalCapture.self, from: data)

        XCTAssertEqual(decoded.id, capture.id)
        XCTAssertEqual(decoded.username, "testuser")
        XCTAssertEqual(decoded.venueName, "Pike Place")
        XCTAssertEqual(decoded.latitude, 47.6062, accuracy: 0.001)
    }

    // MARK: - AnnotatedVenuePin

    func testAnnotatedVenuePinEquality() {
        let pin1 = AnnotatedVenuePin(
            id: "test_1",
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            venueName: "Test",
            venueAddress: nil,
            pins: [],
            photoUrl: nil
        )
        let pin2 = AnnotatedVenuePin(
            id: "test_1",
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            venueName: "Test",
            venueAddress: nil,
            pins: [],
            photoUrl: nil
        )

        XCTAssertEqual(pin1, pin2)
    }

    func testAnnotatedVenuePinDisplayEmoji() {
        // No pins → default emoji
        let empty = AnnotatedVenuePin(
            id: "test",
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            venueName: "Test",
            venueAddress: nil,
            pins: [],
            photoUrl: nil
        )
        XCTAssertEqual(empty.displayEmoji, "\u{1F37D}\u{FE0F}")  // plate with cutlery

        // Numeric rating → default emoji
        let numericPin = CapturePin(
            id: UUID(), userId: UUID(), venueId: UUID(),
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            username: "test", avatarUrl: nil, venueName: "Test",
            venuePhotoUrl: nil, emojiRating: "4", visitedAt: Date(),
            groupIds: [], venueAddress: nil, note: nil, photoUrl: nil
        )
        let withNumeric = AnnotatedVenuePin(
            id: "test",
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            venueName: "Test",
            venueAddress: nil,
            pins: [numericPin],
            photoUrl: nil
        )
        XCTAssertEqual(withNumeric.displayEmoji, "\u{1F37D}\u{FE0F}")
    }

    // MARK: - VenueSelection

    func testVenueSelectionIdentity() {
        let a = VenueSelection(
            name: "Test", coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            applePlaceId: nil, address: nil, existingVenueId: nil
        )
        let b = VenueSelection(
            name: "Test", coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            applePlaceId: nil, address: nil, existingVenueId: nil
        )
        // Each VenueSelection gets a unique ID
        XCTAssertNotEqual(a.id, b.id)
    }
}
