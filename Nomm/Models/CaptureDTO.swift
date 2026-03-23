import Foundation
import CoreLocation

// MARK: - Group membership on a capture

struct CaptureGroupDTO: Decodable {
    let groupId: UUID
    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
    }
}

// MARK: - Raw Supabase DTOs

struct VenueEmbed: Decodable, Identifiable {
    let id: UUID
    let name: String
    let latitude: Double
    let longitude: Double
    let address: String?
    let photoUrl: String?     // venues.photo_url (Google Places cached photo)

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, address
        case photoUrl = "photo_url"
    }
}

struct UserEmbed: Decodable, Identifiable {
    let id: UUID
    let username: String
    let avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, username
        case avatarUrl = "avatar_url"
    }
}

/// Raw row from `captures` with embedded venue + user via PostgREST aliased joins.
struct CaptureDTO: Decodable, Identifiable {
    let id: UUID
    let userId: UUID
    let venueId: UUID
    let emojiRating: String?
    let note: String?
    let photoUrl: String?
    let visitedAt: Date
    let venue: VenueEmbed
    let user: UserEmbed
    let captureGroups: [CaptureGroupDTO]

    enum CodingKeys: String, CodingKey {
        case id
        case userId        = "user_id"
        case venueId       = "venue_id"
        case emojiRating   = "emoji_rating"
        case note
        case photoUrl      = "photo_url"
        case visitedAt     = "visited_at"
        case venue
        case user
        case captureGroups = "capture_groups"
    }
}

// MARK: - View-layer pin model

/// Flat, display-ready struct. MapView and PinView never import CaptureDTO directly.
struct CapturePin: Identifiable {
    let id: UUID
    let userId: UUID
    let venueId: UUID
    let coordinate: CLLocationCoordinate2D
    let username: String
    let avatarUrl: String?
    let venueName: String
    var venuePhotoUrl: String?   // cached Google Places photo for this venue
    let emojiRating: String?
    let visitedAt: Date
    let groupIds: [UUID]
    let venueAddress: String?
    let note: String?
    let photoUrl: String?        // capture-specific user photo
}

extension CapturePin {
    init(_ dto: CaptureDTO) {
        self.init(
            id:           dto.id,
            userId:       dto.userId,
            venueId:      dto.venueId,
            coordinate:   CLLocationCoordinate2D(latitude: dto.venue.latitude,
                                                 longitude: dto.venue.longitude),
            username:     dto.user.username,
            avatarUrl:    dto.user.avatarUrl,
            venueName:    dto.venue.name,
            venuePhotoUrl: dto.venue.photoUrl,
            emojiRating:  dto.emojiRating,
            visitedAt:    dto.visitedAt,
            groupIds:     dto.captureGroups.map { $0.groupId },
            venueAddress: dto.venue.address,
            note:         dto.note,
            photoUrl:     dto.photoUrl
        )
    }
}
