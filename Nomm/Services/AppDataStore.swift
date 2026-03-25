import Foundation
import SwiftUI
import CoreLocation

/// Lightweight JSON-based capture for local persistence.
/// This replaces the SwiftData @Model classes with a simple Codable struct.
struct LocalCapture: Codable, Identifiable, Equatable {
    let id: UUID
    let venueId: UUID
    let userId: UUID
    let username: String
    let avatarUrl: String?
    let emojiRating: String?
    let note: String?
    let photoUrl: String?
    let visitedAt: Date
    let groupIds: [UUID]
    let groupColor: String
    let groupName: String
    let latitude: Double
    let longitude: Double
    let venueName: String
}

/// Single source of truth for the entire app session.
/// Created once in NommApp, injected everywhere via @EnvironmentObject.
/// Persists captures to a JSON file for instant launch; syncs from Supabase.
@MainActor
final class AppDataStore: ObservableObject {
    @Published var captures: [LocalCapture] = []
    @Published var groups: [GroupDTO] = []
    @Published var isInitialSyncComplete: Bool = false
    @Published var isSyncing: Bool = false

    /// Set by AppDataStore, observed by MainTabView toast overlay
    var onNetworkError: ((String) -> Void)?

    private let client = SupabaseService.shared.client
    private var lastSyncDate: Date = .distantPast
    private let minimumSyncInterval: TimeInterval = 300 // 5 minutes

    // MARK: - JSON file persistence

    private static var capturesFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("nomm_captures.json")
    }

    private func loadFromDisk() -> [LocalCapture] {
        guard let data = try? Data(contentsOf: Self.capturesFileURL),
              let captures = try? JSONDecoder.nommDecoder.decode([LocalCapture].self, from: data) else {
            return []
        }
        return captures
    }

    private func saveToDisk(_ captures: [LocalCapture]) {
        let url = Self.capturesFileURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder.nommEncoder.encode(captures) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: - App open flow

    func onAppLaunch(userId: UUID) async {
        // Step 1: Load from disk instantly
        let cached = loadFromDisk()
        if !cached.isEmpty {
            captures = cached
            isInitialSyncComplete = true
            // Loaded from disk cache
            // Background sync
            Task { await syncIfNeeded(userId: userId) }
        } else {
            // First open: fetch from network
            await performInitialSync(userId: userId)
        }

        await fetchGroups(userId: userId)
    }

    // MARK: - Initial sync

    private func performInitialSync(userId: UUID) async {
        isSyncing = true
        defer { isSyncing = false }

        do {
            let fetched = try await fetchCaptures()
            withAnimation(.easeIn(duration: 0.3)) {
                captures = fetched
                isInitialSyncComplete = true
            }
            saveToDisk(fetched)
            lastSyncDate = Date()
        } catch {
            // Initial sync failed — user sees empty state + pull-to-refresh
            onNetworkError?("Couldn't load your captures. Pull to refresh.")
        }
    }

    // MARK: - Delta sync

    func syncIfNeeded(userId: UUID) async {
        guard !isSyncing else { return }
        guard Date().timeIntervalSince(lastSyncDate) > minimumSyncInterval else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            let fetched = try await fetchCaptures()
            captures = fetched
            saveToDisk(fetched)
            lastSyncDate = Date()
        } catch {
            // Background sync failed silently — stale cached data still visible
        }
    }

    /// Force sync (pull to refresh — ignores 5-min guard)
    func forceSync(userId: UUID) async {
        // If a background sync is running, wait for it instead of bailing
        if isSyncing {
            try? await Task.sleep(for: .milliseconds(500))
            guard !isSyncing else { return }
        }

        // Don't publish isSyncing here — it triggers a view re-render that
        // cancels the .refreshable task mid-flight (NSURLError -999).
        do {
            let fetched = try await fetchCaptures()
            captures = fetched
            saveToDisk(fetched)
            lastSyncDate = Date()
        } catch is CancellationError {
            // Task cancelled (user navigated away, view re-rendered) — not a real error
        } catch let error as NSError where error.code == NSURLErrorCancelled {
            // URLSession request cancelled — same cause as above
        } catch {
            onNetworkError?("Couldn't refresh. Check your connection.")
        }

        await fetchGroups(userId: userId)
    }

    // MARK: - Fetch captures from Supabase

    private func fetchCaptures() async throws -> [LocalCapture] {
        struct RawCapture: Decodable {
            let id: UUID
            let userId: UUID
            let venueId: UUID
            let emojiRating: String?
            let note: String?
            let photoUrl: String?
            let visitedAt: Date
            let venue: VenueEmbed
            let user: UserEmbed
            let captureGroups: [CaptureGroupJoin]

            struct CaptureGroupJoin: Decodable {
                let groupId: UUID
                let group: GroupEmbed?

                struct GroupEmbed: Decodable {
                    let colorHex: String
                    let name: String
                    enum CodingKeys: String, CodingKey {
                        case colorHex = "color_hex"
                        case name
                    }
                }

                enum CodingKeys: String, CodingKey {
                    case groupId = "group_id"
                    case group
                }
            }

            enum CodingKeys: String, CodingKey {
                case id
                case userId = "user_id"
                case venueId = "venue_id"
                case emojiRating = "emoji_rating"
                case note
                case photoUrl = "photo_url"
                case visitedAt = "visited_at"
                case venue, user
                case captureGroups = "capture_groups"
            }
        }

        let rawRows: [RawCapture] = try await client
            .from("captures")
            .select("""
                id, user_id, venue_id, emoji_rating, note, photo_url, visited_at,
                venue:venue_id(id, name, latitude, longitude, address, photo_url),
                user:user_id(id, username, avatar_url),
                capture_groups(group_id, group:group_id(color_hex, name))
            """)
            .is("deleted_at", value: nil as Bool?)
            .order("visited_at", ascending: false)
            .limit(500)
            .execute()
            .value

        return rawRows.map { raw in
            let first = raw.captureGroups.first
            return LocalCapture(
                id: raw.id,
                venueId: raw.venueId,
                userId: raw.userId,
                username: raw.user.username,
                avatarUrl: raw.user.avatarUrl,
                emojiRating: raw.emojiRating,
                note: raw.note,
                photoUrl: raw.photoUrl,
                visitedAt: raw.visitedAt,
                groupIds: raw.captureGroups.map { $0.groupId },
                groupColor: first?.group?.colorHex ?? "FF6B35",
                groupName: first?.group?.name ?? "Group",
                latitude: raw.venue.latitude,
                longitude: raw.venue.longitude,
                venueName: raw.venue.name
            )
        }
    }

    // MARK: - Groups (always from network — small payload)

    func fetchGroups(userId: UUID) async {
        do {
            struct Row: Decodable {
                let group: GroupDTO
                enum CodingKeys: String, CodingKey { case group }
            }
            let rows: [Row] = try await client
                .from("group_members")
                .select("group:group_id(id, name, color_hex, invite_code, created_by, type)")
                .eq("user_id", value: userId)
                .execute()
                .value
            groups = rows.map { $0.group }
        } catch {
            // Groups fetch failed — groups tab shows cached/empty state
        }
    }

    // MARK: - Local mutations

    func addCapture(_ capture: LocalCapture) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            captures.insert(capture, at: 0)
        }
        saveToDisk(captures)
    }

    func deleteCapture(captureId: UUID) async throws {
        let removed = captures.first { $0.id == captureId }
        withAnimation(.easeOut(duration: 0.2)) {
            captures.removeAll { $0.id == captureId }
        }
        saveToDisk(captures)

        do {
            try await client
                .from("captures")
                .update(["deleted_at": ISO8601DateFormatter().string(from: Date())])
                .eq("id", value: captureId)
                .execute()
        } catch {
            // Restore on failure
            if let removed {
                withAnimation {
                    captures.insert(removed, at: 0)
                    captures.sort { $0.visitedAt > $1.visitedAt }
                }
                saveToDisk(captures)
            }
            throw error
        }
    }

    // MARK: - Sign out

    func clearAll() async {
        captures = []
        groups = []
        isInitialSyncComplete = false
        lastSyncDate = .distantPast
        try? FileManager.default.removeItem(at: Self.capturesFileURL)
        try? FileManager.default.removeItem(at: GroupViewModel.feedCacheURL)
        VenueDetailViewModel.clearCache()
    }
}

// MARK: - JSON coders with ISO8601 date handling

private extension JSONDecoder {
    static let nommDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

private extension JSONEncoder {
    static let nommEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}
