import Foundation

struct GroupDTO: Identifiable, Hashable {
    let id: UUID
    let name: String
    let colorHex: String
    let inviteCode: String
    let createdBy: UUID?
    let groupType: String  // "private", "school", "city" — future: discoverable groups

    enum CodingKeys: String, CodingKey {
        case id, name
        case colorHex   = "color_hex"
        case inviteCode = "invite_code"
        case createdBy  = "created_by"
        case groupType  = "type"
    }
}

extension GroupDTO: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id         = try c.decode(UUID.self, forKey: .id)
        name       = try c.decode(String.self, forKey: .name)
        colorHex   = try c.decode(String.self, forKey: .colorHex)
        inviteCode = try c.decode(String.self, forKey: .inviteCode)
        createdBy  = try c.decodeIfPresent(UUID.self, forKey: .createdBy)
        groupType  = (try? c.decode(String.self, forKey: .groupType)) ?? "private"
    }
}

struct MemberDetailDTO: Decodable {
    let user: UserEmbed
    let role: String

    enum CodingKeys: String, CodingKey {
        case user = "user"
        case role
    }
}

/// Aggregated leaderboard entry for one venue within a group.
struct GroupTopSpot {
    let venueName: String
    let count: Int
    let latestEmoji: String?
}

/// A single item in a group's activity feed — one capture shared to that group.
struct GroupFeedItem: Decodable, Identifiable {
    let id: UUID
    let emojiRating: String?
    let note: String?
    let visitedAt: Date
    let venue: VenueEmbed
    let user: UserEmbed

    enum CodingKeys: String, CodingKey {
        case id
        case emojiRating = "emoji_rating"
        case note
        case visitedAt   = "visited_at"
        case venue
        case user
    }
}

// MARK: - Reactions

struct ReactionDTO: Codable, Identifiable {
    let id: UUID
    let captureId: UUID
    let userId: UUID
    let emoji: String

    enum CodingKeys: String, CodingKey {
        case id
        case captureId = "capture_id"
        case userId    = "user_id"
        case emoji
    }
}

/// A capture in the cross-group activity feed (includes photo + group associations).
struct FeedCapture: Codable, Identifiable {
    let id: UUID
    let emojiRating: String?
    let note: String?
    let photoUrl: String?
    let visitedAt: Date
    let venue: VenueEmbed
    let user: UserEmbed
    let captureGroups: [CaptureGroupDTO]

    enum CodingKeys: String, CodingKey {
        case id
        case emojiRating   = "emoji_rating"
        case note
        case photoUrl      = "photo_url"
        case visitedAt     = "visited_at"
        case venue, user
        case captureGroups = "capture_groups"
    }
}
