import Foundation
import CoreLocation
import MapKit

@MainActor
final class VenueDetailViewModel: ObservableObject {
    @Published var info: VenueInfo? = nil
    @Published var isLoading = false

    /// In-memory cache keyed by a string key (venueId or coordinate hash).
    private static var cache: [String: VenueInfo] = [:]

    /// Load venue details for a known Supabase venue.
    func load(venueId: UUID, coordinate: CLLocationCoordinate2D? = nil, venueName: String? = nil) async {
        let key = venueId.uuidString
        if let cached = Self.cache[key] {
            info = cached
            return
        }

        isLoading = true
        defer { isLoading = false }

        var result = VenueInfo()

        // Step 1: Supabase data
        if let row = await fetchFromSupabase(venueId: venueId) {
            result.photoUrl            = row.photoUrl
            result.phone               = row.phone
            result.website             = row.website
            result.priceLevel          = row.priceLevel
            result.isOpenNow           = row.openingHours?.openNow
            result.weekdayDescriptions = row.openingHours?.weekdayDescriptions ?? []
        }

        // Step 2: Enrich from MapKit (always try — it's free)
        if let coord = coordinate, let name = venueName {
            await enrichFromMapKit(&result, name: name, coordinate: coord)
        }

        info = result
        Self.cache[key] = result
    }

    /// Load venue details for a POI with no Supabase record (MapKit only).
    func loadFromMapKit(name: String, coordinate: CLLocationCoordinate2D) async {
        let key = "\(String(format: "%.5f", coordinate.latitude))_\(String(format: "%.5f", coordinate.longitude))_\(name)"
        if let cached = Self.cache[key] {
            info = cached
            return
        }

        isLoading = true
        defer { isLoading = false }

        var result = VenueInfo()
        await enrichFromMapKit(&result, name: name, coordinate: coordinate)

        info = result
        if result.phone != nil || result.website != nil || result.category != nil {
            Self.cache[key] = result
        }
    }

    static func clearCache() {
        cache.removeAll()
    }

    // MARK: - Private

    private struct Row: Decodable {
        let photoUrl: String?
        let phone: String?
        let website: String?
        let priceLevel: Int?
        let openingHours: OpeningHoursJSON?
        enum CodingKeys: String, CodingKey {
            case photoUrl = "photo_url"
            case phone, website
            case priceLevel   = "price_level"
            case openingHours = "opening_hours"
        }
    }

    private func fetchFromSupabase(venueId: UUID) async -> Row? {
        let rows: [Row]? = try? await SupabaseService.shared.client
            .from("venues")
            .select("photo_url, phone, website, price_level, opening_hours")
            .eq("id", value: venueId)
            .limit(1)
            .execute()
            .value
        return rows?.first
    }

    private func enrichFromMapKit(_ result: inout VenueInfo, name: String, coordinate: CLLocationCoordinate2D) async {
        guard let mapItem = await searchMapKit(name: name, coordinate: coordinate) else { return }

        result.phone    = result.phone   ?? mapItem.phoneNumber
        result.website  = result.website ?? mapItem.url?.absoluteString
        result.address  = result.address ?? mapItem.placemark.formattedAddress
        result.category = result.category ?? Self.categoryLabel(for: mapItem.pointOfInterestCategory)
    }

    private func searchMapKit(name: String, coordinate: CLLocationCoordinate2D) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 200,
            longitudinalMeters: 200
        )
        request.resultTypes = .pointOfInterest

        guard let response = try? await MKLocalSearch(request: request).start() else { return nil }

        return response.mapItems
            .filter { item in
                guard let itemName = item.name else { return false }
                let a = itemName.lowercased()
                let b = name.lowercased()
                return a.contains(String(b.prefix(8))) || b.contains(String(a.prefix(8)))
            }
            .min(by: {
                $0.placemark.coordinate.distance(to: coordinate) < $1.placemark.coordinate.distance(to: coordinate)
            })
    }

    /// Convert MKPointOfInterestCategory to a human-readable label.
    private static func categoryLabel(for category: MKPointOfInterestCategory?) -> String? {
        guard let category else { return nil }
        switch category {
        case .restaurant: return "Restaurant"
        case .cafe:       return "Cafe"
        case .bakery:     return "Bakery"
        case .brewery:    return "Brewery"
        case .foodMarket: return "Food Market"
        case .nightlife:  return "Bar"
        case .winery:     return "Winery"
        case .hotel:      return "Hotel"
        default:          return nil
        }
    }
}

// formattedAddress extension is defined in CaptureViewModel.swift
