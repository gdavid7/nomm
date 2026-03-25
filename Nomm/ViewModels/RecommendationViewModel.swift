import Foundation
import CoreLocation

/// A single venue recommendation derived from friends' captures.
struct VenueRecommendation: Identifiable {
    let venueId: UUID
    let venueName: String
    let coordinate: CLLocationCoordinate2D
    let address: String?
    let friendCount: Int              // how many distinct friends captured this
    let totalCaptures: Int            // total captures at this venue
    let averageRating: Double?        // avg bites rating (1–5), nil if no numeric ratings
    let topEmoji: String?             // most common emoji rating
    let lastVisited: Date             // most recent capture
    let friends: [FriendVisit]        // who went and when
    var distance: CLLocationDistance?  // from current user, if known

    var id: UUID { venueId }

    struct FriendVisit: Identifiable {
        let userId: UUID
        let username: String
        let avatarUrl: String?
        let emojiRating: String?
        let visitedAt: Date
        var id: UUID { userId }
    }
}

@MainActor
final class RecommendationViewModel: ObservableObject {
    @Published var recommendations: [VenueRecommendation] = []
    @Published var isLoading = false

    private let client = SupabaseService.shared.client

    /// Fetch recommendations: venues your group-mates visited that you haven't.
    func fetch(userId: UUID, userLocation: CLLocationCoordinate2D?) async {
        isLoading = true
        defer { isLoading = false }

        do {
            // Step 1: Get the user's group IDs
            let groupIds = try await fetchUserGroupIds(userId: userId)
            guard !groupIds.isEmpty else {
                recommendations = []
                return
            }

            // Step 2: Get all captures from these groups (not by current user)
            let friendCaptures = try await fetchGroupCaptures(groupIds: groupIds, excludeUserId: userId)

            // Step 3: Get user's own venue IDs (to exclude)
            let myVenueIds = try await fetchMyVenueIds(userId: userId)

            // Step 4: Build recommendations
            recommendations = buildRecommendations(
                from: friendCaptures,
                excludingVenues: myVenueIds,
                userLocation: userLocation
            )
        } catch {
            // Recommendation fetch failed — shows empty state
        }
    }

    // MARK: - Private

    private struct GroupIdRow: Decodable {
        let groupId: UUID
        enum CodingKeys: String, CodingKey { case groupId = "group_id" }
    }

    private func fetchUserGroupIds(userId: UUID) async throws -> [UUID] {
        let rows: [GroupIdRow] = try await client
            .from("group_members")
            .select("group_id")
            .eq("user_id", value: userId)
            .execute()
            .value
        return rows.map { $0.groupId }
    }

    private struct FriendCapture: Decodable {
        let id: UUID
        let venueId: UUID
        let emojiRating: String?
        let visitedAt: Date
        let venue: VenueEmbed
        let user: UserEmbed

        enum CodingKeys: String, CodingKey {
            case id
            case venueId     = "venue_id"
            case emojiRating = "emoji_rating"
            case visitedAt   = "visited_at"
            case venue, user
        }
    }

    private func fetchGroupCaptures(groupIds: [UUID], excludeUserId: UUID) async throws -> [FriendCapture] {
        let captures: [FriendCapture] = try await client
            .from("captures")
            .select("id, venue_id, emoji_rating, visited_at, venue:venue_id(id, name, latitude, longitude, address), user:user_id(id, username, avatar_url), capture_groups!inner(group_id)")
            .in("capture_groups.group_id", values: groupIds)
            .neq("user_id", value: excludeUserId)
            .is("deleted_at", value: nil as Bool?)
            .order("visited_at", ascending: false)
            .limit(500)
            .execute()
            .value
        // Deduplicate by capture ID (shared to multiple groups)
        var seen = Set<UUID>()
        return captures.filter { seen.insert($0.id).inserted }
    }

    private struct VenueIdRow: Decodable { let venueId: UUID; enum CodingKeys: String, CodingKey { case venueId = "venue_id" } }

    private func fetchMyVenueIds(userId: UUID) async throws -> Set<UUID> {
        let rows: [VenueIdRow] = try await client
            .from("captures")
            .select("venue_id")
            .eq("user_id", value: userId)
            .is("deleted_at", value: nil as Bool?)
            .execute()
            .value
        return Set(rows.map { $0.venueId })
    }

    private func buildRecommendations(
        from captures: [FriendCapture],
        excludingVenues myVenueIds: Set<UUID>,
        userLocation: CLLocationCoordinate2D?
    ) -> [VenueRecommendation] {
        // Group captures by venue
        let grouped = Dictionary(grouping: captures, by: { $0.venueId })

        var recs: [VenueRecommendation] = grouped.compactMap { venueId, captures in
            // Exclude venues user has already been to
            guard !myVenueIds.contains(venueId) else { return nil }
            guard let first = captures.first else { return nil }

            // Unique friends
            var seenUsers = Set<UUID>()
            let friends: [VenueRecommendation.FriendVisit] = captures.compactMap { cap in
                guard seenUsers.insert(cap.user.id).inserted else { return nil }
                return .init(
                    userId: cap.user.id,
                    username: cap.user.username,
                    avatarUrl: cap.user.avatarUrl,
                    emojiRating: cap.emojiRating,
                    visitedAt: cap.visitedAt
                )
            }

            // Average numeric rating
            let numericRatings = captures
                .compactMap { $0.emojiRating }
                .compactMap { Int($0) }
                .filter { (1...5).contains($0) }
            let avgRating = numericRatings.isEmpty ? nil : Double(numericRatings.reduce(0, +)) / Double(numericRatings.count)

            // Most common emoji
            var emojiFreq: [String: Int] = [:]
            for cap in captures {
                if let e = cap.emojiRating, Int(e) == nil, !e.isEmpty {
                    emojiFreq[e, default: 0] += 1
                }
            }
            let topEmoji = emojiFreq.max(by: { $0.value < $1.value })?.key

            let coord = CLLocationCoordinate2D(latitude: first.venue.latitude, longitude: first.venue.longitude)
            let distance = userLocation.map { coord.distance(to: $0) }

            return VenueRecommendation(
                venueId: venueId,
                venueName: first.venue.name,
                coordinate: coord,
                address: first.venue.address,
                friendCount: friends.count,
                totalCaptures: captures.count,
                averageRating: avgRating,
                topEmoji: topEmoji,
                lastVisited: captures.map { $0.visitedAt }.max() ?? first.visitedAt,
                friends: friends,
                distance: distance
            )
        }

        // Score & sort: prioritize friend count, then recency, then proximity
        recs.sort { a, b in
            let scoreA = recScore(a)
            let scoreB = recScore(b)
            return scoreA > scoreB
        }

        return Array(recs.prefix(20))
    }

    /// Composite score: friends * 10 + recency bonus + proximity bonus
    private func recScore(_ rec: VenueRecommendation) -> Double {
        var score = Double(rec.friendCount) * 10.0

        // Recency: captures in last 7 days get a boost
        let daysSinceLastVisit = max(0, -rec.lastVisited.timeIntervalSinceNow / 86400)
        if daysSinceLastVisit < 7 { score += 5.0 }
        else if daysSinceLastVisit < 30 { score += 2.0 }

        // Proximity bonus: closer venues score higher
        if let dist = rec.distance {
            if dist < 1000 { score += 8.0 }
            else if dist < 5000 { score += 4.0 }
            else if dist < 20000 { score += 1.0 }
        }

        // Rating bonus
        if let avg = rec.averageRating {
            score += avg * 1.5
        }

        return score
    }
}
