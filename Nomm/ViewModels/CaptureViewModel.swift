import Foundation
import CoreLocation
import UIKit

// MARK: - Venue selection (output of Step 1 picker)

struct VenueSelection: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
    let googlePlaceId: String?        // nil for manual entries
    let address: String?
    let existingVenueId: UUID?        // non-nil if already in our DB

    var displayName: String { name }
}

// MARK: - Custom venue model (Supabase-only places not in Apple Maps)

struct NearbyVenue: Decodable, Identifiable {
    let id: UUID
    let name: String
    let latitude: Double
    let longitude: Double
    let address: String?
    let googlePlaceId: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, address
        case googlePlaceId = "google_place_id"
    }
}

// MARK: - ViewModel

@MainActor
final class CaptureViewModel: ObservableObject {
    @Published var googleResults: [GoogleVenueSpot] = []
    @Published var customVenues: [NearbyVenue] = []
    @Published var isSearching = false
    @Published var isSubmitting = false
    @Published var errorMessage: String?

    private let client = SupabaseService.shared.client
    private var searchTask: Task<Void, Never>?

    static let maxCaptureDistance: CLLocationDistance = 500

    // MARK: - Rate limit pre-check

    /// Check if a venue can be captured before showing the capture sheet.
    /// Returns nil if OK, or an error message if rate-limited.
    func checkRateLimit(userId: UUID, venueId: UUID) async -> String? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let cutoff = formatter.string(from: Date(timeIntervalSinceNow: -12 * 3600))
        struct RecentCapture: Decodable {
            let id: UUID
            let visitedAt: Date
            enum CodingKeys: String, CodingKey {
                case id
                case visitedAt = "visited_at"
            }
        }
        let recent: [RecentCapture]? = try? await client
            .from("captures").select("id, visited_at")
            .eq("user_id", value: userId)
            .eq("venue_id", value: venueId)
            .gte("visited_at", value: cutoff)
            .limit(1).execute().value
        guard let last = recent?.first else { return nil }
        let remaining = last.visitedAt.addingTimeInterval(12 * 3600).timeIntervalSinceNow
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours > 0 {
            return "You already captured this spot. Try again in \(hours)h \(minutes)m."
        }
        return "You already captured this spot. Try again in \(minutes)m."
    }

    // MARK: - Search

    func scheduleSearch(query: String, near location: CLLocationCoordinate2D?) {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await search(query: query, near: location)
        }
    }

    func search(query: String, near location: CLLocationCoordinate2D?) async {
        isSearching = true
        defer { isSearching = false }

        guard let location else { googleResults = []; customVenues = []; return }

        async let googleTask = googleSearch(query: query, near: location)
        async let customTask = supabaseVenues(near: location)
        let (spots, dbVenues) = await (googleTask, customTask)

        googleResults = spots
            .filter { $0.coordinate.distance(to: location) <= Self.maxCaptureDistance }
            .sorted { $0.coordinate.distance(to: location) < $1.coordinate.distance(to: location) }

        // Dedup DB venues against Google results by place_id or proximity
        customVenues = dbVenues.filter { venue in
            if let placeId = venue.googlePlaceId {
                return !spots.contains { $0.id == placeId }
            }
            return !spots.contains { $0.coordinate.distance(to: venue.coordinate) < 30 }
        }
    }

    // MARK: - Unified save

    func saveCapture(selection: VenueSelection, userId: UUID, username: String,
                     avatarUrl: String? = nil, emojiRating: String?, note: String?,
                     photo: UIImage? = nil, groupIds: [UUID]? = nil) async throws -> CapturePin {
        isSubmitting = true
        defer { isSubmitting = false }

        let venueId = try await resolveVenueId(for: selection, createdBy: userId)
        return try await insertCapture(
            venueId: venueId, coordinate: selection.coordinate,
            venueName: selection.name,
            userId: userId, username: username, avatarUrl: avatarUrl,
            emojiRating: emojiRating, note: note, photo: photo,
            groupIds: groupIds)
    }

    // MARK: - Private search helpers

    private func googleSearch(query: String, near location: CLLocationCoordinate2D) async -> [GoogleVenueSpot] {
        let radius = Self.maxCaptureDistance * 2.5
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            return await GooglePlacesService.shared.nearbySearch(
                center: location, radiusMeters: radius)
        }
        return await GooglePlacesService.shared.textSearch(
            query: query, center: location, radiusMeters: radius)
    }

    private func supabaseVenues(near location: CLLocationCoordinate2D) async -> [NearbyVenue] {
        let delta = Self.maxCaptureDistance / 111_000
        let lat = location.latitude, lon = location.longitude
        let venues: [NearbyVenue]? = try? await client
            .from("venues")
            .select("id, name, latitude, longitude, address, google_place_id")
            .gte("latitude",  value: lat - delta).lte("latitude",  value: lat + delta)
            .gte("longitude", value: lon - delta).lte("longitude", value: lon + delta)
            .limit(50)
            .execute()
            .value
        return (venues ?? []).filter { $0.coordinate.distance(to: location) <= Self.maxCaptureDistance }
    }

    // MARK: - Private venue resolution

    /// Finds or creates a venue in the DB for a given selection.
    /// Uses google_place_id for exact matching (no fuzzy proximity).
    private func resolveVenueId(for selection: VenueSelection, createdBy userId: UUID) async throws -> UUID {
        // Already resolved (user-created venue from DB)
        if let existingId = selection.existingVenueId { return existingId }

        // Look up by Google Place ID (exact match)
        if let placeId = selection.googlePlaceId {
            struct VenueID: Decodable { let id: UUID }
            let hit: [VenueID] = try await client
                .from("venues").select("id")
                .eq("google_place_id", value: placeId)
                .limit(1).execute().value
            if let found = hit.first { return found.id }
        }

        // Create new venue (handle race condition: another request may have inserted the same google_place_id)
        let venueId = UUID()
        do {
            try await client
                .from("venues")
                .insert(VenueInsert(id: venueId, name: selection.name,
                                    latitude: selection.coordinate.latitude,
                                    longitude: selection.coordinate.longitude,
                                    address: selection.address,
                                    googlePlaceId: selection.googlePlaceId,
                                    createdBy: userId))
                .execute()
            return venueId
        } catch {
            // Unique constraint violation — re-fetch the existing venue
            if let placeId = selection.googlePlaceId {
                struct VenueID: Decodable { let id: UUID }
                if let hit: [VenueID] = try? await client
                    .from("venues").select("id")
                    .eq("google_place_id", value: placeId)
                    .limit(1).execute().value,
                   let found = hit.first {
                    return found.id
                }
            }
            throw error
        }
    }

    private func insertCapture(venueId: UUID, coordinate: CLLocationCoordinate2D,
                               venueName: String, userId: UUID, username: String,
                               avatarUrl: String?, emojiRating: String?, note: String?,
                               photo: UIImage?, groupIds: [UUID]? = nil) async throws -> CapturePin {
        // Rate limit: 1 capture per user per venue per 12 hours
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let cutoff = formatter.string(from: Date(timeIntervalSinceNow: -12 * 3600))
        struct RecentCapture: Decodable {
            let id: UUID
            let visitedAt: Date
            enum CodingKeys: String, CodingKey {
                case id
                case visitedAt = "visited_at"
            }
        }
        let recent: [RecentCapture] = try await client
            .from("captures").select("id, visited_at")
            .eq("user_id", value: userId)
            .eq("venue_id", value: venueId)
            .gte("visited_at", value: cutoff)
            .limit(1).execute().value
        if let last = recent.first {
            let remaining = last.visitedAt.addingTimeInterval(12 * 3600).timeIntervalSinceNow
            throw CaptureError.tooSoon(remaining: max(remaining, 60))
        }

        let captureId = UUID()
        let now = Date()
        try await client
            .from("captures")
            .insert(CaptureInsert(id: captureId, userId: userId, venueId: venueId,
                                  emojiRating: emojiRating, note: note, photoUrl: nil,
                                  visitedAt: ISO8601DateFormatter().string(from: now)))
            .execute()

        // Share to user-selected groups (falls back to all user groups if none specified)
        let resolvedGroupIds: [UUID]
        if let groupIds, !groupIds.isEmpty {
            resolvedGroupIds = groupIds
        } else {
            struct GroupRow: Decodable {
                let groupId: UUID
                enum CodingKeys: String, CodingKey { case groupId = "group_id" }
            }
            let groupRows: [GroupRow] = (try? await client
                .from("group_members")
                .select("group_id")
                .eq("user_id", value: userId)
                .execute()
                .value) ?? []
            resolvedGroupIds = groupRows.map { $0.groupId }
        }

        if !resolvedGroupIds.isEmpty {
            struct CaptureGroupInsert: Encodable {
                let captureId: UUID, groupId: UUID
                enum CodingKeys: String, CodingKey {
                    case captureId = "capture_id"
                    case groupId   = "group_id"
                }
            }
            let rows = resolvedGroupIds.map { CaptureGroupInsert(captureId: captureId, groupId: $0) }
            try? await client.from("capture_groups").insert(rows).execute()
        }

        // Upload photo (best-effort)
        var photoUrl: String? = nil
        if let photo {
            do {
                photoUrl = try await ImageUploadService.shared.uploadCapturePhoto(
                    photo, userId: userId, captureId: captureId)
                try await client.from("captures")
                    .update(["photo_url": photoUrl])
                    .eq("id", value: captureId)
                    .execute()
            } catch {
                print("Photo upload failed (capture still saved): \(error)")
            }
        }

        return CapturePin(
            id: captureId, userId: userId, venueId: venueId, coordinate: coordinate,
            username: username, avatarUrl: avatarUrl, venueName: venueName,
            venuePhotoUrl: nil,
            emojiRating: emojiRating, visitedAt: now,
            groupIds: resolvedGroupIds, venueAddress: nil, note: note, photoUrl: photoUrl
        )
    }
}

// MARK: - Encodable payloads

private struct VenueInsert: Encodable {
    let id: UUID, name: String, latitude: Double, longitude: Double
    let address: String?, googlePlaceId: String?, createdBy: UUID
    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, address
        case googlePlaceId = "google_place_id"
        case createdBy     = "created_by"
    }
}

enum CaptureError: LocalizedError {
    case tooSoon(remaining: TimeInterval)
    var errorDescription: String? {
        switch self {
        case .tooSoon(let remaining):
            let hours = Int(remaining) / 3600
            let minutes = (Int(remaining) % 3600) / 60
            if hours > 0 {
                return "You've already logged this spot. Try again in \(hours)h \(minutes)m."
            } else {
                return "You've already logged this spot. Try again in \(minutes)m."
            }
        }
    }
}

private struct CaptureInsert: Encodable {
    let id: UUID, userId: UUID, venueId: UUID
    let emojiRating: String?, note: String?, photoUrl: String?, visitedAt: String
    enum CodingKeys: String, CodingKey {
        case id
        case userId      = "user_id"
        case venueId     = "venue_id"
        case emojiRating = "emoji_rating"
        case note
        case photoUrl    = "photo_url"
        case visitedAt   = "visited_at"
    }
}
