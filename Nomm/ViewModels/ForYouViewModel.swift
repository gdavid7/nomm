import Foundation

struct UserCapture: Decodable, Identifiable {
    let id: UUID
    let emojiRating: String?
    let visitedAt: Date
    let venue: VenueEmbed

    enum CodingKeys: String, CodingKey {
        case id
        case emojiRating = "emoji_rating"
        case visitedAt   = "visited_at"
        case venue
    }
}

@MainActor
final class ForYouViewModel: ObservableObject {
    @Published var captures: [UserCapture] = []
    @Published var isLoading = false

    private let client = SupabaseService.shared.client

    // MARK: - Computed stats

    var totalCount: Int { captures.count }

    var thisMonthCount: Int {
        let cal = Calendar.current
        let now = Date()
        return captures.filter { cal.isDate($0.visitedAt, equalTo: now, toGranularity: .month) }.count
    }

    var uniqueVenueCount: Int {
        Set(captures.map { $0.venue.id }).count
    }

    /// Emojis used, sorted most → least, only non-zero — tracks ALL emojis, not just defaults
    var emojiBreakdown: [(emoji: String, count: Int)] {
        var freq: [String: Int] = [:]
        for capture in captures {
            if let emoji = capture.emojiRating, !emoji.isEmpty {
                freq[emoji, default: 0] += 1
            }
        }
        return freq
            .map { (emoji: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
    }

    /// Top 5 most-visited venues
    var topVenues: [(name: String, count: Int)] {
        let grouped = Dictionary(grouping: captures, by: { $0.venue.name })
        return grouped
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
            .prefix(5)
            .map { $0 }
    }

    // MARK: - Fetch

    func fetch(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let results: [UserCapture] = try await client
                .from("captures")
                .select("id, emoji_rating, visited_at, venue:venue_id(id, name, latitude, longitude, address)")
                .eq("user_id", value: userId)
                .order("visited_at", ascending: false)
                .limit(1000)
                .execute()
                .value
            captures = results
        } catch {
            // ForYou fetch failed — tab shows empty state
        }
    }
}
