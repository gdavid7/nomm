import Foundation
import SwiftUI
import MapKit
import Combine

@MainActor
final class MapViewModel: ObservableObject {
    @Published var pins: [CapturePin] = []
    @Published var groups: [GroupDTO] = []
    @Published var venueSpots: [GoogleVenueSpot] = []
    @Published var selectedGroupId: UUID? = nil
    @Published var cameraPosition: MapCameraPosition = .automatic
    @Published var isLoading = false
    @Published var fetchFailed = false

    private var venueSearchTask: Task<Void, Never>?
    private var backgroundRefreshTask: Task<Void, Never>?
    private var currentUserId: UUID?
    private var lastSearchCenter: CLLocationCoordinate2D?
    private static let minimumSearchDistance: CLLocationDistance = 200

    // Diagnostic counters — watch these in console to verify caching
    private var googleCallCount = 0
    private var cacheHitCount = 0
    private var skipCount = 0

    // MARK: - Cell-key grid system (searched_zones)

    private static let gridSize: Double = 0.005  // ~500m per cell

    // MARK: - Computed: filtered pins (group filter applied)

    var filteredPins: [CapturePin] {
        let userGroupIds = Set(groups.map { $0.id })
        let visible = pins.filter { pin in
            pin.groupIds.isEmpty || pin.groupIds.contains(where: { userGroupIds.contains($0) })
        }
        guard let gid = selectedGroupId else { return visible }
        return visible.filter { $0.groupIds.contains(gid) }
    }

    // MARK: - Computed: unified annotation array

    private static let maxUncapturedPins = 25

    var allAnnotatedPins: [AnnotatedVenuePin] {
        var captured: [AnnotatedVenuePin] = []
        var uncaptured: [AnnotatedVenuePin] = []
        var coveredVenueIds = Set<UUID>()

        // Google-sourced venue spots
        for spot in venueSpots {
            let nearby = filteredPins
                .filter { $0.coordinate.distance(to: spot.coordinate) < 40 }
                .sorted { $0.visitedAt > $1.visitedAt }
            nearby.forEach { coveredVenueIds.insert($0.venueId) }

            let pin = AnnotatedVenuePin(
                id: "g_\(spot.id)",
                coordinate: spot.coordinate,
                venueName: spot.name,
                venueAddress: spot.address,
                googlePlaceId: spot.id,
                pins: nearby,
                photoUrl: spot.photoUrl ?? nearby.first?.venuePhotoUrl,
                rating: spot.rating,
                priceLevel: spot.priceLevel
            )
            if pin.isCaptured { captured.append(pin) } else { uncaptured.append(pin) }
        }

        // Orphaned captures (venue not in current venueSpots)
        let grouped = Dictionary(grouping: filteredPins, by: { $0.venueId })
        for (venueId, group) in grouped {
            guard !coveredVenueIds.contains(venueId), let first = group.first else { continue }
            let sorted = group.sorted { $0.visitedAt > $1.visitedAt }
            captured.append(AnnotatedVenuePin(
                id: "p_\(venueId.uuidString)",
                coordinate: first.coordinate,
                venueName: first.venueName,
                venueAddress: first.venueAddress,
                googlePlaceId: nil,
                pins: sorted,
                photoUrl: first.venuePhotoUrl,
                rating: nil,
                priceLevel: nil
            ))
        }

        // All captured venues always show; uncaptured capped to nearest to center
        if uncaptured.count > Self.maxUncapturedPins, let center = lastSearchCenter {
            uncaptured.sort { $0.coordinate.distance(to: center) < $1.coordinate.distance(to: center) }
            uncaptured = Array(uncaptured.prefix(Self.maxUncapturedPins))
        }

        return captured + uncaptured
    }

    // MARK: - Services

    let locationService = LocationService()

    private let client = SupabaseService.shared.client
    private var cancellables = Set<AnyCancellable>()

    init() {
        locationService.$coordinate
            .compactMap { $0 }
            .first()
            .sink { [weak self] coord in
                self?.cameraPosition = .region(MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
            }
            .store(in: &cancellables)
    }

    func onAppear(userId: UUID) async {
        currentUserId = userId
        print("[Map] onAppear — userId: \(userId)")
        locationService.requestWhenInUse()
        async let capturesTask: () = fetchCaptures()
        async let groupsTask: ()   = fetchGroups(userId: userId)
        await (capturesTask, groupsTask)
        print("[Map] onAppear complete — \(pins.count) pins, \(groups.count) groups")
        startBackgroundRefresh()
    }

    private func startBackgroundRefresh() {
        backgroundRefreshTask?.cancel()
        backgroundRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))  // 5 minutes
                guard !Task.isCancelled, let self else { break }
                print("[Map] Background refresh firing")
                await self.fetchCaptures()
            }
        }
    }

    func fetchGroups(userId: UUID) async {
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
            print("[Map] Groups fetch error: \(error)")
        }
    }

    // MARK: - Cell key helpers

    /// Snaps a coordinate to the nearest grid point (~500m cells).
    /// All locations within the same cell produce the identical key.
    private static func cellKey(for coordinate: CLLocationCoordinate2D) -> String {
        let snappedLat = (coordinate.latitude / gridSize).rounded() * gridSize
        let snappedLng = (coordinate.longitude / gridSize).rounded() * gridSize
        return String(format: "%.3f_%.3f", snappedLat, snappedLng)
    }

    /// Generate 5 cell keys for the 4 corners + center of the viewport.
    /// Handles edge case where viewport overlaps multiple grid cells.
    private static func viewportCellKeys(for region: MKCoordinateRegion) -> [String] {
        let c = region.center
        let dLat = region.span.latitudeDelta / 2
        let dLng = region.span.longitudeDelta / 2

        let points = [
            c,                                                                          // center
            CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude - dLng), // top-left
            CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLng), // top-right
            CLLocationCoordinate2D(latitude: c.latitude - dLat, longitude: c.longitude - dLng), // bottom-left
            CLLocationCoordinate2D(latitude: c.latitude - dLat, longitude: c.longitude + dLng), // bottom-right
        ]

        // Deduplicate — corners in the same cell produce the same key
        var seen = Set<String>()
        var keys: [String] = []
        for pt in points {
            let key = cellKey(for: pt)
            if seen.insert(key).inserted { keys.append(key) }
        }
        return keys
    }

    // MARK: - Searched zones: check freshness

    /// Returns the set of cell keys that are fresh (searched within 72h OR permanently seeded).
    private func freshCellKeys(_ keys: [String]) async -> Set<String> {
        let cutoff = ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -72 * 3600))
        struct Row: Decodable {
            let cellKey: String
            enum CodingKeys: String, CodingKey { case cellKey = "cell_key" }
        }
        do {
            // is_seeded=true zones are permanently fresh and never trigger a Google API call
            let rows: [Row] = try await client
                .from("searched_zones")
                .select("cell_key")
                .in("cell_key", values: keys)
                .or("is_seeded.eq.true,last_searched_at.gte.\(cutoff)")
                .execute()
                .value
            print("[Map] freshCellKeys: \(rows.count)/\(keys.count) fresh")
            return Set(rows.map { $0.cellKey })
        } catch {
            print("[Map] freshCellKeys ERROR: \(error)")
            return []
        }
    }

    /// Upserts all cell keys with the current timestamp after a successful Google search.
    private func markCellsSearched(_ keys: [String], userId: UUID) async {
        struct Row: Encodable {
            let cellKey: String
            let lastSearchedAt: String
            let searchedBy: UUID
            enum CodingKeys: String, CodingKey {
                case cellKey = "cell_key"
                case lastSearchedAt = "last_searched_at"
                case searchedBy = "searched_by"
            }
        }
        let now = ISO8601DateFormatter().string(from: Date())
        let rows = keys.map { Row(cellKey: $0, lastSearchedAt: now, searchedBy: userId) }
        do {
            try await client
                .from("searched_zones")
                .upsert(rows, onConflict: "cell_key")
                .execute()
            print("[Map] Marked \(keys.count) cells as searched")
        } catch {
            print("[Map] markCellsSearched ERROR: \(error)")
        }
    }

    // MARK: - Venue search (full caching pipeline)

    func scheduleVenueSearch(for region: MKCoordinateRegion) {
        // Step 1: 200m movement threshold — skip if barely moved
        if let last = lastSearchCenter,
           last.distance(to: region.center) < Self.minimumSearchDistance {
            skipCount += 1
            print("[Map] SKIP — moved <200m (skip #\(skipCount))")
            return
        }

        // Step 2: 500ms debounce — only run after map settles
        venueSearchTask?.cancel()
        venueSearchTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }

            lastSearchCenter = region.center
            let center = region.center
            let latM = region.span.latitudeDelta * 111_000
            let lonM = region.span.longitudeDelta * 111_000 * cos(center.latitude * .pi / 180)
            let radius = min(sqrt(latM * latM + lonM * lonM) / 2, 1500)

            // Step 3: Generate 5 cell keys (4 corners + center)
            let cellKeys = Self.viewportCellKeys(for: region)
            print("[Map] Venue search — \(cellKeys.count) cells: \(cellKeys.joined(separator: ", "))")

            // Step 4: Query searched_zones for all keys in one call
            let fresh = await freshCellKeys(cellKeys)
            let staleKeys = cellKeys.filter { !fresh.contains($0) }

            var spots: [GoogleVenueSpot]

            if staleKeys.isEmpty {
                // Step 5: ALL cells fresh → load from Supabase only, skip Google entirely
                cacheHitCount += 1
                print("[Map] ✅ CACHE HIT #\(cacheHitCount) — all \(cellKeys.count) cells fresh, loading from Supabase")
                spots = await GooglePlacesService.shared.loadVenuesFromDB(
                    center: center, radiusMeters: radius)
                print("[Map] Supabase returned \(spots.count) cached venues")
                print("[Map] SESSION STATS — Google calls: \(googleCallCount), Cache hits: \(cacheHitCount), Skips: \(skipCount)")
            } else {
                // Step 6: Some cells stale → fire Google Nearby Search
                googleCallCount += 1
                print("[Map] ❌ CACHE MISS #\(googleCallCount) — \(staleKeys.count)/\(cellKeys.count) cells stale, calling Google")
                spots = await GooglePlacesService.shared.nearbySearch(
                    center: center, radiusMeters: radius)
                print("[Map] Google API returned \(spots.count) venues")
                print("[Map] SESSION STATS — Google calls: \(googleCallCount), Cache hits: \(cacheHitCount), Skips: \(skipCount)")

                // Fire-and-forget: DB insert + zone marking + photo enrichment + photo caching
                if let userId = currentUserId {
                    let keysToMark = cellKeys
                    let spotsToProcess = spots
                    Task {
                        await GooglePlacesService.shared.cacheVenuesToDB(spotsToProcess, createdBy: userId)
                        await markCellsSearched(keysToMark, userId: userId)

                        // Step A: immediately populate photo URLs from DB for already-cached venues
                        let placeIds = spotsToProcess.map { $0.id }
                        let existingPhotos = await GooglePlacesService.shared.fetchExistingPhotoUrls(for: placeIds)
                        if !existingPhotos.isEmpty {
                            Task { @MainActor [weak self] in
                                guard let self else { return }
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    for (placeId, photoUrl) in existingPhotos {
                                        if let i = self.venueSpots.firstIndex(where: { $0.id == placeId }),
                                           self.venueSpots[i].photoUrl == nil {
                                            self.venueSpots[i].photoUrl = photoUrl
                                        }
                                    }
                                }
                            }
                        }

                        // Step B: mark already-known photos so cachePhotos skips them
                        var enrichedSpots = spotsToProcess
                        for (placeId, photoUrl) in existingPhotos {
                            if let i = enrichedSpots.firstIndex(where: { $0.id == placeId }) {
                                enrichedSpots[i].photoUrl = photoUrl
                            }
                        }

                        // Step C: cache photos for venues that genuinely don't have one yet
                        await GooglePlacesService.shared.cachePhotos(spots: enrichedSpots) { @Sendable [weak self] placeId, photoUrl in
                            Task { @MainActor [weak self] in
                                guard let self else { return }
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    if let i = self.venueSpots.firstIndex(where: { $0.id == placeId }) {
                                        self.venueSpots[i].photoUrl = photoUrl
                                    }
                                }
                                print("[Map] Photo ready for \(placeId)")
                            }
                        }
                    }
                }
            }

            guard !Task.isCancelled else { return }

            // Merge new spots into existing, preserving cached photo URLs
            var spotsById = Dictionary(uniqueKeysWithValues: venueSpots.map { ($0.id, $0) })
            let existingIds = Set(spotsById.keys)
            for spot in spots {
                if let existing = spotsById[spot.id], existing.photoUrl != nil, spot.photoUrl == nil {
                    var merged = spot
                    merged.photoUrl = existing.photoUrl
                    spotsById[spot.id] = merged
                } else {
                    spotsById[spot.id] = spot
                }
            }

            // Trim spots >3km from current center to prevent unbounded growth
            let trimmedById = spotsById.filter { $0.value.coordinate.distance(to: center) <= 3000 }
            let trimmedIds = Set(trimmedById.keys)

            // Update existing spots in-place (photo updates, out-of-range removal) — no animation
            venueSpots = venueSpots.compactMap { trimmedById[$0.id] }

            // Batch-add genuinely new spots so MapKit isn't overwhelmed all at once
            let newSpots = trimmedById.values.filter { !existingIds.contains($0.id) }
            let sorted = newSpots.sorted { $0.coordinate.distance(to: center) < $1.coordinate.distance(to: center) }
            let batchSize = 5
            for batchStart in stride(from: 0, to: sorted.count, by: batchSize) {
                let end = min(batchStart + batchSize, sorted.count)
                let batch = Array(sorted[batchStart..<end])
                withAnimation(.easeIn(duration: 0.2)) {
                    venueSpots.append(contentsOf: batch)
                }
                if end < sorted.count {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                }
            }

            // Also add any trimmed spots that were already existing but got removed above (edge case)
            let coveredIds = Set(venueSpots.map { $0.id })
            let missed = trimmedById.values.filter { !coveredIds.contains($0.id) }
            if !missed.isEmpty { venueSpots.append(contentsOf: missed) }

            print("[Map] venueSpots now \(venueSpots.count) (\(newSpots.count) new added in batches, trimmed to 3km, total in 3km: \(trimmedIds.count))")
        }
    }

    func addPin(_ pin: CapturePin) {
        pins.insert(pin, at: 0)
    }

    func deleteCapture(captureId: UUID) async throws {
        // Grab photo_url before deleting so we can clean up storage
        struct PhotoRow: Decodable { let photoUrl: String?; enum CodingKeys: String, CodingKey { case photoUrl = "photo_url" } }
        let photoRows: [PhotoRow]? = try? await client
            .from("captures").select("photo_url")
            .eq("id", value: captureId).limit(1).execute().value
        let photoUrl = photoRows?.first?.photoUrl

        try await client
            .from("captures")
            .delete()
            .eq("id", value: captureId)
            .execute()
        pins.removeAll { $0.id == captureId }

        // Best-effort storage cleanup
        if let photoUrl, let path = photoUrl.split(separator: "/object/public/").last.map(String.init) {
            // path is like "capture-photos/userId/captureId/filename"
            let bucket = path.split(separator: "/").first.map(String.init) ?? ""
            let filePath = path.split(separator: "/").dropFirst().joined(separator: "/")
            if !bucket.isEmpty, !filePath.isEmpty {
                try? await client.storage.from(bucket).remove(paths: [filePath])
            }
        }
    }

    func fetchCaptures() async {
        isLoading = true
        fetchFailed = false
        defer { isLoading = false }

        for attempt in 1...3 {
            do {
                let dtos: [CaptureDTO] = try await client
                    .from("captures")
                    .select("id, user_id, venue_id, emoji_rating, note, photo_url, visited_at, venue:venue_id(id, name, latitude, longitude, address, photo_url), user:user_id(id, username, avatar_url), capture_groups(group_id)")
                    .order("visited_at", ascending: false)
                    .limit(500)
                    .execute()
                    .value
                let newPins = dtos.map { CapturePin($0) }
                print("[Map] Fetched \(newPins.count) captures")
                pins.removeAll()
                let batchSize = 10
                for batchStart in stride(from: 0, to: newPins.count, by: batchSize) {
                    let end = min(batchStart + batchSize, newPins.count)
                    withAnimation(.easeIn(duration: 0.2)) {
                        pins.append(contentsOf: Array(newPins[batchStart..<end]))
                    }
                    if end < newPins.count {
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                }
                fetchFailed = false
                return
            } catch {
                print("[Map] Captures fetch error (attempt \(attempt)/3): \(error)")
                if attempt < 3 {
                    try? await Task.sleep(for: .milliseconds(500 * UInt64(attempt)))
                } else {
                    fetchFailed = true
                }
            }
        }
    }
}
