import Foundation

struct UserProfile: Codable, Identifiable {
    let id: UUID
    var username: String
    var avatarUrl: String?
    var emojiHistory: [String] = []
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case avatarUrl    = "avatar_url"
        case emojiHistory = "emoji_history"
        case createdAt    = "created_at"
    }
}

extension UserProfile {
    // Custom decoder so missing emoji_history column (before migration) returns empty array
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id           = try c.decode(UUID.self,   forKey: .id)
        username     = try c.decode(String.self, forKey: .username)
        avatarUrl    = try c.decodeIfPresent(String.self, forKey: .avatarUrl)
        emojiHistory = (try? c.decode([String].self, forKey: .emojiHistory)) ?? []
        createdAt    = try c.decode(Date.self,   forKey: .createdAt)
    }
}
