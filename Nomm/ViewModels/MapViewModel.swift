import Foundation
import SwiftUI
import MapKit
import Combine

// MARK: - Discovery pin (anonymized popular venue from all Nomm users)

struct DiscoveryPin: Identifiable {
    let venueId: UUID
    let venueName: String
    let coordinate: CLLocationCoordinate2D
    let captureCount: Int
    var id: UUID { venueId }
}

@MainActor
final class MapViewModel: ObservableObject {
    @Published var cameraPosition: MapCameraPosition = .automatic
    @Published var selectedGroupId: UUID? = nil
    @Published var discoveryPins: [DiscoveryPin] = []
    @Published var newCityMessage: String? = nil

    var lastSearchCenter: CLLocationCoordinate2D?
    private var homeCoordinate: CLLocationCoordinate2D?
    private var lastCityCheckCenter: CLLocationCoordinate2D?
    private static let newCityThreshold: CLLocationDistance = 80_000 // 50 miles ≈ 80km
    let locationService = LocationService()
    private var cancellables = Set<AnyCancellable>()
    private let client = SupabaseService.shared.client
    private var hasFetchedDiscovery = false

    init() {
        locationService.$coordinate
            .compactMap { $0 }
            .first()
            .sink { [weak self] coord in
                self?.cameraPosition = .region(MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
                ))
                self?.homeCoordinate = coord
            }
            .store(in: &cancellables)
    }

    func onAppear(userId: UUID) {
        locationService.requestWhenInUse()
        // Fetch all discovery pins globally (once per app session)
        guard !hasFetchedDiscovery else { return }
        hasFetchedDiscovery = true
        Task { await fetchAllDiscoveryPins() }
    }

    // MARK: - Social pins from AppDataStore

    func socialAnnotations(
        captures: [LocalCapture],
        userLocation: CLLocationCoordinate2D?
    ) -> [AnnotatedVenuePin] {
        let filtered = selectedGroupId.map { gid in
            captures.filter { $0.groupIds.contains(gid) }
        } ?? captures

        let grouped = Dictionary(grouping: filtered, by: { $0.venueId })

        var annotations: [AnnotatedVenuePin] = grouped.compactMap { venueId, group in
            guard let first = group.first else { return nil }
            let sorted = group.sorted { $0.visitedAt > $1.visitedAt }
            let pins = sorted.map { lc in
                CapturePin(
                    id: lc.id, userId: lc.userId, venueId: lc.venueId,
                    coordinate: CLLocationCoordinate2D(latitude: lc.latitude, longitude: lc.longitude),
                    username: lc.username, avatarUrl: lc.avatarUrl,
                    venueName: lc.venueName, venuePhotoUrl: nil,
                    emojiRating: lc.emojiRating, visitedAt: lc.visitedAt,
                    groupIds: lc.groupIds, venueAddress: nil,
                    note: lc.note, photoUrl: lc.photoUrl
                )
            }
            return AnnotatedVenuePin(
                id: "s_\(venueId.uuidString)",
                coordinate: CLLocationCoordinate2D(latitude: first.latitude, longitude: first.longitude),
                venueName: first.venueName,
                venueAddress: nil,
                pins: pins,
                photoUrl: sorted.first(where: { $0.photoUrl != nil })?.photoUrl
            )
        }

        if annotations.count > 150, let loc = userLocation {
            annotations.sort { $0.coordinate.distance(to: loc) < $1.coordinate.distance(to: loc) }
            annotations = Array(annotations.prefix(150))
        }

        return annotations
    }

    // MARK: - Build annotation from a tapped Apple Maps POI

    func annotationForPOI(
        coord: CLLocationCoordinate2D,
        name: String,
        allCaptures: [LocalCapture]
    ) -> AnnotatedVenuePin {
        let nearby = allCaptures.filter { lc in
            CLLocationCoordinate2D(latitude: lc.latitude, longitude: lc.longitude)
                .distance(to: coord) < 150
                && lc.venueName.lowercased() == name.lowercased()
        }
        let sorted = nearby.sorted { $0.visitedAt > $1.visitedAt }
        let pins = sorted.map { lc in
            CapturePin(
                id: lc.id, userId: lc.userId, venueId: lc.venueId,
                coordinate: CLLocationCoordinate2D(latitude: lc.latitude, longitude: lc.longitude),
                username: lc.username, avatarUrl: lc.avatarUrl,
                venueName: lc.venueName, venuePhotoUrl: nil,
                emojiRating: lc.emojiRating, visitedAt: lc.visitedAt,
                groupIds: lc.groupIds, venueAddress: nil,
                note: lc.note, photoUrl: lc.photoUrl
            )
        }
        return AnnotatedVenuePin(
            id: "poi_\(String(format: "%.5f", coord.latitude))_\(String(format: "%.5f", coord.longitude))",
            coordinate: coord,
            venueName: name,
            venueAddress: nil,
            pins: pins,
            photoUrl: sorted.first(where: { $0.photoUrl != nil })?.photoUrl
        )
    }

    func onCameraChange(region: MKCoordinateRegion) {
        lastSearchCenter = region.center
    }

    /// Verify a tapped map feature is a food-related POI.
    /// Returns the matched MKMapItem (for category extraction) or nil if not food.
    func verifyFoodVenue(name: String, coordinate: CLLocationCoordinate2D) async -> MKMapItem? {
        guard !name.isEmpty else { return nil }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 200,
            longitudinalMeters: 200
        )
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [
            .restaurant, .cafe, .bakery, .brewery, .foodMarket, .nightlife
        ])

        guard let response = try? await MKLocalSearch(request: request).start() else { return nil }

        return response.mapItems.first { item in
            item.placemark.coordinate.distance(to: coordinate) < 100
        }
    }

    /// Check if the camera has moved to a new city (50+ miles from home).
    /// Call this with captures to compute friend activity in the area.
    func checkNewCity(center: CLLocationCoordinate2D, captures: [LocalCapture]) {
        guard let home = homeCoordinate else { return }

        // Debounce: don't re-check if we haven't moved much since last check
        if let lastCheck = lastCityCheckCenter,
           center.distance(to: lastCheck) < 10_000 { return }
        lastCityCheckCenter = center

        let distFromHome = center.distance(to: home)

        if distFromHome > Self.newCityThreshold {
            // Count friend captures near the camera center
            let nearbyCaptures = captures.filter { cap in
                let capCoord = CLLocationCoordinate2D(latitude: cap.latitude, longitude: cap.longitude)
                return capCoord.distance(to: center) < 20_000 // 20km radius
            }
            let uniqueFriends = Set(nearbyCaptures.map { $0.username })
            let venueCount = Set(nearbyCaptures.map { $0.venueId }).count

            if let firstFriend = uniqueFriends.first {
                let friendText = uniqueFriends.count == 1
                    ? firstFriend
                    : "\(uniqueFriends.count) friends"
                newCityMessage = "\(friendText) captured \(venueCount) \(venueCount == 1 ? "spot" : "spots") nearby"
            } else {
                newCityMessage = nil
            }
        } else {
            newCityMessage = nil
        }
    }

    // MARK: - Discovery layer (popular venues from all Nomm users)

    /// Fetch all venues globally that have at least one capture.
    /// Called once on map appear; refreshed on force-sync.
    func fetchAllDiscoveryPins() async {
        struct CaptureRow: Decodable {
            let venueId: UUID
            let venue: VenueEmbed
            enum CodingKeys: String, CodingKey {
                case venueId = "venue_id"
                case venue
            }
        }

        // Single query: all non-deleted captures with their venue, up to 1000
        let rows: [CaptureRow]? = try? await client
            .from("captures")
            .select("venue_id, venue:venue_id(id, name, latitude, longitude)")
            .is("deleted_at", value: nil as Bool?)
            .limit(1000)
            .execute()
            .value

        guard let rows, !rows.isEmpty else {
            discoveryPins = []
            return
        }

        // Count captures per venue
        var countsByVenue: [UUID: Int] = [:]
        var venueInfo: [UUID: VenueEmbed] = [:]
        for row in rows {
            countsByVenue[row.venueId, default: 0] += 1
            if venueInfo[row.venueId] == nil { venueInfo[row.venueId] = row.venue }
        }

        discoveryPins = venueInfo.compactMap { venueId, venue in
            let count = countsByVenue[venueId] ?? 0
            guard count >= 1 else { return nil }
            return DiscoveryPin(
                venueId: venueId,
                venueName: venue.name,
                coordinate: CLLocationCoordinate2D(latitude: venue.latitude, longitude: venue.longitude),
                captureCount: count
            )
        }
        .sorted { $0.captureCount > $1.captureCount }
    }

    /// Refresh discovery pins (called from force-sync / pull-to-refresh).
    func refreshDiscoveryPins() {
        Task { await fetchAllDiscoveryPins() }
    }

    /// Filter discovery pins to only show where there are no friend pins nearby.
    func filteredDiscoveryPins(socialPins: [AnnotatedVenuePin]) -> [DiscoveryPin] {
        // Don't show discovery pins when a group filter is active
        guard selectedGroupId == nil else { return [] }

        let socialCoords = Set(socialPins.map { "\(String(format: "%.4f", $0.coordinate.latitude)),\(String(format: "%.4f", $0.coordinate.longitude))" })

        return discoveryPins.filter { pin in
            // Don't show discovery pin if there's already a social pin within 100m
            let key = "\(String(format: "%.4f", pin.coordinate.latitude)),\(String(format: "%.4f", pin.coordinate.longitude))"
            if socialCoords.contains(key) { return false }
            return !socialPins.contains { $0.coordinate.distance(to: pin.coordinate) < 100 }
        }
    }
}
