import Foundation

@MainActor
final class GroupViewModel: ObservableObject {
    @Published var groups: [GroupDTO] = []
    @Published var members: [MemberDetailDTO] = []
    @Published var feedItems: [GroupFeedItem] = []
    @Published var topSpots: [GroupTopSpot] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    // Cross-group activity feed
    @Published var feedCaptures: [FeedCapture] = []
    @Published var memberCounts: [UUID: Int] = [:]
    @Published var isFeedLoading = false
    @Published var hasMoreFeed = false
    private var feedPage = 0
    private let pageSize = 20

    private let client = SupabaseService.shared.client

    // MARK: - Fetch user's groups

    func fetchGroups(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            struct Row: Decodable {
                let group: GroupDTO
                enum CodingKeys: String, CodingKey { case group }
            }
            let rows: [Row] = try await client
                .from("group_members")
                .select("group:group_id(id, name, color_hex, invite_code, created_by)")
                .eq("user_id", value: userId)
                .execute()
                .value
            groups = rows.map { $0.group }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Create group

    func createGroup(name: String, colorHex: String, userId: UUID) async throws {
        let groupId = UUID()
        let inviteCode = Self.generateInviteCode()

        struct GroupInsert: Encodable {
            let id: UUID, name: String
            let colorHex: String, inviteCode: String, createdBy: UUID
            enum CodingKeys: String, CodingKey {
                case id, name
                case colorHex   = "color_hex"
                case inviteCode = "invite_code"
                case createdBy  = "created_by"
            }
        }
        struct MemberInsert: Encodable {
            let groupId: UUID, userId: UUID, role: String
            enum CodingKeys: String, CodingKey {
                case groupId = "group_id"
                case userId  = "user_id"
                case role
            }
        }

        try await client.from("groups")
            .insert(GroupInsert(id: groupId, name: name,
                                colorHex: colorHex, inviteCode: inviteCode,
                                createdBy: userId))
            .execute()
        try await client.from("group_members")
            .insert(MemberInsert(groupId: groupId, userId: userId, role: "admin"))
            .execute()
    }

    // MARK: - Join group (auto-shares all past captures to the new group)

    @discardableResult
    func joinGroup(code: String, userId: UUID) async throws -> GroupDTO {
        let normalised = code.trimmingCharacters(in: .whitespaces).uppercased()
        let matches: [GroupDTO] = try await client
            .from("groups")
            .select("id, name, color_hex, invite_code, created_by")
            .eq("invite_code", value: normalised)
            .limit(1)
            .execute()
            .value
        guard let group = matches.first else { throw GroupError.invalidCode }

        // Check if the user is already a member
        struct IDOnly: Decodable { let groupId: UUID; enum CodingKeys: String, CodingKey { case groupId = "group_id" } }
        let existing: [IDOnly] = try await client
            .from("group_members")
            .select("group_id")
            .eq("group_id", value: group.id)
            .eq("user_id", value: userId)
            .limit(1)
            .execute()
            .value
        guard existing.isEmpty else { throw GroupError.alreadyMember }

        struct MemberInsert: Encodable {
            let groupId: UUID, userId: UUID, role: String
            enum CodingKeys: String, CodingKey {
                case groupId = "group_id"
                case userId  = "user_id"
                case role
            }
        }
        try await client.from("group_members")
            .insert(MemberInsert(groupId: group.id, userId: userId, role: "member"))
            .execute()

        // Automatically share all past captures to this group
        await sharePastCaptures(groupId: group.id, userId: userId)

        return group
    }

    // MARK: - Fetch members

    func fetchMembers(groupId: UUID) async {
        do {
            let rows: [MemberDetailDTO] = try await client
                .from("group_members")
                .select("user:user_id(id, username, avatar_url), role")
                .eq("group_id", value: groupId)
                .execute()
                .value
            members = rows
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Leave group

    func leaveGroup(groupId: UUID, userId: UUID) async throws {
        try await client
            .from("group_members")
            .delete()
            .eq("group_id", value: groupId)
            .eq("user_id", value: userId)
            .execute()
        groups.removeAll { $0.id == groupId }
    }

    // MARK: - Activity feed

    func fetchFeed(groupId: UUID) async {
        do {
            let items: [GroupFeedItem] = try await client
                .from("captures")
                .select("id, emoji_rating, note, visited_at, venue:venue_id(id, name, latitude, longitude, address), user:user_id(id, username, avatar_url), capture_groups!inner(group_id)")
                .eq("capture_groups.group_id", value: groupId)
                .order("visited_at", ascending: false)
                .limit(200)
                .execute()
                .value
            feedItems = items
            computeTopSpots()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Top spots (derived from feed)

    private func computeTopSpots() {
        guard feedItems.count >= 1 else { topSpots = []; return }
        var seen: [UUID: (name: String, count: Int, latestEmoji: String?)] = [:]
        for item in feedItems {
            let id = item.venue.id
            if var entry = seen[id] {
                entry.count += 1
                seen[id] = entry
            } else {
                seen[id] = (name: item.venue.name, count: 1, latestEmoji: item.emojiRating)
            }
        }
        topSpots = seen.values
            .sorted { $0.count > $1.count }
            .prefix(5)
            .map { GroupTopSpot(venueName: $0.name, count: $0.count, latestEmoji: $0.latestEmoji) }
    }

    // MARK: - Cross-group activity feed

    func fetchFeedCaptures(userId: UUID, groupId: UUID?) async {
        isFeedLoading = true
        defer { isFeedLoading = false }

        let gids: [UUID]
        if let gid = groupId {
            gids = [gid]
        } else {
            gids = groups.map { $0.id }
        }
        guard !gids.isEmpty else {
            feedCaptures = []
            hasMoreFeed = false
            return
        }

        feedPage = 0
        do {
            let items: [FeedCapture]
            if gids.count == 1 {
                items = try await client
                    .from("captures")
                    .select("id, emoji_rating, note, photo_url, visited_at, venue:venue_id(id, name, latitude, longitude, address, photo_url), user:user_id(id, username, avatar_url), capture_groups!inner(group_id)")
                    .eq("capture_groups.group_id", value: gids[0])
                    .order("visited_at", ascending: false)
                    .range(from: 0, to: pageSize - 1)
                    .execute()
                    .value
            } else {
                items = try await client
                    .from("captures")
                    .select("id, emoji_rating, note, photo_url, visited_at, venue:venue_id(id, name, latitude, longitude, address, photo_url), user:user_id(id, username, avatar_url), capture_groups!inner(group_id)")
                    .in("capture_groups.group_id", values: gids)
                    .order("visited_at", ascending: false)
                    .range(from: 0, to: pageSize - 1)
                    .execute()
                    .value
            }
            // Deduplicate (captures shared to multiple groups)
            var seen = Set<UUID>()
            feedCaptures = items.filter { seen.insert($0.id).inserted }
            hasMoreFeed = items.count >= pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadMoreFeedCaptures(userId: UUID, groupId: UUID?) async {
        guard hasMoreFeed, !isFeedLoading else { return }
        isFeedLoading = true
        defer { isFeedLoading = false }

        let gids: [UUID]
        if let gid = groupId {
            gids = [gid]
        } else {
            gids = groups.map { $0.id }
        }
        guard !gids.isEmpty else { return }

        let nextPage = feedPage + 1
        let from = nextPage * pageSize
        let to = from + pageSize - 1

        do {
            let items: [FeedCapture]
            if gids.count == 1 {
                items = try await client
                    .from("captures")
                    .select("id, emoji_rating, note, photo_url, visited_at, venue:venue_id(id, name, latitude, longitude, address, photo_url), user:user_id(id, username, avatar_url), capture_groups!inner(group_id)")
                    .eq("capture_groups.group_id", value: gids[0])
                    .order("visited_at", ascending: false)
                    .range(from: from, to: to)
                    .execute()
                    .value
            } else {
                items = try await client
                    .from("captures")
                    .select("id, emoji_rating, note, photo_url, visited_at, venue:venue_id(id, name, latitude, longitude, address, photo_url), user:user_id(id, username, avatar_url), capture_groups!inner(group_id)")
                    .in("capture_groups.group_id", values: gids)
                    .order("visited_at", ascending: false)
                    .range(from: from, to: to)
                    .execute()
                    .value
            }
            var seen = Set(feedCaptures.map { $0.id })
            let unique = items.filter { seen.insert($0.id).inserted }
            feedCaptures.append(contentsOf: unique)
            feedPage = nextPage
            hasMoreFeed = items.count >= pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resetFeed() {
        feedCaptures = []
        feedPage = 0
        hasMoreFeed = false
    }

    // MARK: - Member counts (for management section)

    func fetchMemberCounts() async {
        let groupIds = groups.map { $0.id }
        guard !groupIds.isEmpty else { memberCounts = [:]; return }
        struct Row: Decodable {
            let groupId: UUID
            enum CodingKeys: String, CodingKey { case groupId = "group_id" }
        }
        let rows: [Row] = (try? await client
            .from("group_members")
            .select("group_id")
            .in("group_id", values: groupIds)
            .execute()
            .value) ?? []
        var counts: [UUID: Int] = [:]
        for row in rows { counts[row.groupId, default: 0] += 1 }
        memberCounts = counts
    }

    // MARK: - Helpers

    private func sharePastCaptures(groupId: UUID, userId: UUID) async {
        struct IDOnly: Decodable { let id: UUID }
        guard let captures: [IDOnly] = try? await client
            .from("captures").select("id")
            .eq("user_id", value: userId)
            .limit(1000)
            .execute().value,
              !captures.isEmpty else { return }

        struct CaptureGroupRow: Encodable {
            let captureId: UUID, groupId: UUID
            enum CodingKeys: String, CodingKey {
                case captureId = "capture_id"
                case groupId   = "group_id"
            }
        }
        let rows = captures.map { CaptureGroupRow(captureId: $0.id, groupId: groupId) }
        try? await client.from("capture_groups").upsert(rows, ignoreDuplicates: true).execute()
    }

    private static func generateInviteCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<6).map { _ in chars.randomElement()! })
        return "NOMM-\(code)"
    }
}

enum GroupError: LocalizedError {
    case invalidCode
    case alreadyMember
    var errorDescription: String? {
        switch self {
        case .invalidCode:   return "No group found with that invite code."
        case .alreadyMember: return "you're already in this one 👀"
        }
    }
}
