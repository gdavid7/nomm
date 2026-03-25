import Foundation
import CoreLocation
import MapKit
import UIKit

// MARK: - Venue selection (output of Step 1 picker)

struct VenueSelection: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
    let applePlaceId: String?       // MKMapItem identifier for dedup
    let address: String?
    let existingVenueId: UUID?      // non-nil if already in our DB
}

// MARK: - Search result for the venue picker

struct VenueSearchResult: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    let address: String?
    let applePlaceId: String?
}

// MARK: - Custom venue model (Supabase-only)

struct NearbyVenue: Decodable, Identifiable {
    let id: UUID
    let name: String
    let latitude: Double
    let longitude: Double
    let address: String?
    let applePlaceId: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, address
        case applePlaceId = "apple_place_id"
    }
}

// MARK: - ViewModel

@MainActor
final class CaptureViewModel: ObservableObject {
    @Published var searchResults: [VenueSearchResult] = []
    @Published var customVenues: [NearbyVenue] = []
    @Published var isSearching = false
    @Published var isSubmitting = false
    @Published var errorMessage: String?

    private let client = SupabaseService.shared.client
    private var searchTask: Task<Void, Never>?

    static let maxCaptureDistance: CLLocationDistance = 1000
    private static let rateLimitWindow: TimeInterval = 12 * 3600 // 12 hours

    // MARK: - Rate limit shared query

    private struct RecentCapture: Decodable {
        let id: UUID
        let visitedAt: Date
        enum CodingKeys: String, CodingKey {
            case id
            case visitedAt = "visited_at"
        }
    }

    private func fetchRecentCapture(userId: UUID, venueId: UUID) async -> RecentCapture? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let cutoff = formatter.string(from: Date(timeIntervalSinceNow: -Self.rateLimitWindow))
        let recent: [RecentCapture]? = try? await client
            .from("captures").select("id, visited_at")
            .eq("user_id", value: userId)
            .eq("venue_id", value: venueId)
            .gte("visited_at", value: cutoff)
            .limit(1).execute().value
        return recent?.first
    }

    private static func formatRemainingTime(_ remaining: TimeInterval) -> String {
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    // MARK: - Rate limit pre-check

    func checkRateLimit(userId: UUID, venueId: UUID) async -> String? {
        guard let last = await fetchRecentCapture(userId: userId, venueId: venueId) else { return nil }
        let remaining = last.visitedAt.addingTimeInterval(Self.rateLimitWindow).timeIntervalSinceNow
        return "You already captured this spot. Try again in \(Self.formatRemainingTime(remaining))."
    }

    // MARK: - Search (MKLocalSearch + Supabase)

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

        guard let location else { searchResults = []; customVenues = []; return }

        async let appleTask = appleSearch(query: query, near: location)
        async let customTask = supabaseVenues(near: location)
        let (appleResults, dbVenues) = await (appleTask, customTask)

        searchResults = appleResults
            .filter { $0.coordinate.distance(to: location) <= Self.maxCaptureDistance }
            .sorted { $0.coordinate.distance(to: location) < $1.coordinate.distance(to: location) }

        // Dedup DB venues against Apple results by proximity
        customVenues = dbVenues.filter { venue in
            !appleResults.contains { $0.coordinate.distance(to: venue.coordinate) < 50 }
        }
    }

    // MARK: - Save capture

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

    // MARK: - Private: MKLocalSearch

    private func appleSearch(query: String, near location: CLLocationCoordinate2D) async -> [VenueSearchResult] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query.isEmpty ? "restaurant" : query
        request.region = MKCoordinateRegion(
            center: location,
            latitudinalMeters: Self.maxCaptureDistance * 2.5,
            longitudinalMeters: Self.maxCaptureDistance * 2.5
        )
        request.resultTypes = .pointOfInterest

        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }

        return response.mapItems.compactMap { item in
            guard let name = item.name else { return nil }
            let coord = item.placemark.coordinate
            // Stable ID from name + coordinate (MKMapItem.identifier requires iOS 18+)
            let stableId = "\(name)_\(String(format: "%.5f", coord.latitude))_\(String(format: "%.5f", coord.longitude))"
            return VenueSearchResult(
                id: stableId,
                name: name,
                coordinate: coord,
                address: item.placemark.formattedAddress,
                applePlaceId: nil
            )
        }
    }

    private func supabaseVenues(near location: CLLocationCoordinate2D) async -> [NearbyVenue] {
        let delta = Self.maxCaptureDistance / 111_000
        let lat = location.latitude, lon = location.longitude
        let venues: [NearbyVenue]? = try? await client
            .from("venues")
            .select("id, name, latitude, longitude, address, apple_place_id")
            .gte("latitude",  value: lat - delta).lte("latitude",  value: lat + delta)
            .gte("longitude", value: lon - delta).lte("longitude", value: lon + delta)
            .limit(50)
            .execute()
            .value
        return (venues ?? []).filter { $0.coordinate.distance(to: location) <= Self.maxCaptureDistance }
    }

    // MARK: - Private: venue resolution

    private func resolveVenueId(for selection: VenueSelection, createdBy userId: UUID) async throws -> UUID {
        if let existingId = selection.existingVenueId { return existingId }

        // Look up by Apple Place ID (exact match)
        if let placeId = selection.applePlaceId {
            struct VenueID: Decodable { let id: UUID }
            let hit: [VenueID] = try await client
                .from("venues").select("id")
                .eq("apple_place_id", value: placeId)
                .limit(1).execute().value
            if let found = hit.first { return found.id }
        }

        // Fallback: match by name + proximity (within 100m)
        struct NearbyMatch: Decodable {
            let id: UUID
            let name: String
            let latitude: Double
            let longitude: Double
        }
        let delta = 100.0 / 111_000 // ~100m
        let lat = selection.coordinate.latitude
        let lon = selection.coordinate.longitude
        let nearby: [NearbyMatch] = (try? await client
            .from("venues").select("id, name, latitude, longitude")
            .gte("latitude", value: lat - delta).lte("latitude", value: lat + delta)
            .gte("longitude", value: lon - delta).lte("longitude", value: lon + delta)
            .limit(10).execute().value) ?? []

        if let match = nearby.first(where: {
            $0.name.lowercased() == selection.name.lowercased()
                && CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                    .distance(to: selection.coordinate) < 100
        }) {
            return match.id
        }

        // Create new venue
        let venueId = UUID()
        try await client
            .from("venues")
            .insert(VenueInsert(id: venueId, name: selection.name,
                                latitude: selection.coordinate.latitude,
                                longitude: selection.coordinate.longitude,
                                address: selection.address,
                                applePlaceId: selection.applePlaceId,
                                createdBy: userId))
            .execute()
        return venueId
    }

    private func insertCapture(venueId: UUID, coordinate: CLLocationCoordinate2D,
                               venueName: String, userId: UUID, username: String,
                               avatarUrl: String?, emojiRating: String?, note: String?,
                               photo: UIImage?, groupIds: [UUID]? = nil) async throws -> CapturePin {
        // Rate limit: 1 capture per user per venue per 12 hours
        if let last = await fetchRecentCapture(userId: userId, venueId: venueId) {
            let remaining = last.visitedAt.addingTimeInterval(Self.rateLimitWindow).timeIntervalSinceNow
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

        // Share to groups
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
            _ = try? await client.from("capture_groups").insert(rows).execute()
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
                // Photo upload failed — capture saved without photo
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
    let address: String?, applePlaceId: String?, createdBy: UUID
    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, address
        case applePlaceId = "apple_place_id"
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

// MARK: - MKPlacemark address helper

extension MKPlacemark {
    var formattedAddress: String? {
        [subThoroughfare, thoroughfare, locality, administrativeArea]
            .compactMap { $0 }
            .joined(separator: " ")
            .nilIfEmpty
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
