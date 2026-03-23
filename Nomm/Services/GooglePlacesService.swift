import Foundation
import CoreLocation
import UIKit
import Supabase

// MARK: - Google Places API response types

struct GooglePlacesResponse: Decodable {
    let places: [GooglePlace]?
}

struct GooglePlace: Decodable {
    let id: String
    let displayName: GoogleDisplayName?
    let location: GoogleLatLng?
    let formattedAddress: String?
    let rating: Double?
    let priceLevel: String?
    let photos: [GooglePhoto]?
    let internationalPhoneNumber: String?
    let websiteUri: String?
    let regularOpeningHours: GoogleOpeningHours?
}

struct GoogleDisplayName: Decodable {
    let text: String
}

struct GoogleLatLng: Decodable {
    let latitude: Double
    let longitude: Double
}

struct GooglePhoto: Decodable {
    let name: String       // resource name: "places/{id}/photos/{ref}"
    let widthPx: Int?
    let heightPx: Int?
}

struct GoogleOpeningHours: Decodable {
    let openNow: Bool?
    let weekdayDescriptions: [String]?
}

// MARK: - View-layer venue spot (output of this service)

struct GoogleVenueSpot: Identifiable, Equatable {
    let id: String                          // Google place_id
    let name: String
    let coordinate: CLLocationCoordinate2D
    let address: String?
    var photoUrl: String?                   // Supabase CDN URL (after caching)
    let photoReference: String?             // Google photo resource name (for fetching)
    let rating: Double?
    let priceLevel: Int?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.photoUrl == rhs.photoUrl
    }
}

// MARK: - Service

actor GooglePlacesService {
    static let shared = GooglePlacesService()
    private init() {}

    private let client = SupabaseService.shared.client

    private var apiKey: String {
        Bundle.main.infoDictionary?["GOOGLE_PLACES_API_KEY"] as? String ?? ""
    }

    // MARK: - Public: Google Nearby Search (no caching — caching is in MapViewModel)

    func nearbySearch(
        center: CLLocationCoordinate2D,
        radiusMeters: Double
    ) async -> [GoogleVenueSpot] {
        return await searchNearbyGoogle(center: center, radiusMeters: radiusMeters)
    }

    // MARK: - Public: load cached venues from Supabase by bounding box

    func loadVenuesFromDB(
        center: CLLocationCoordinate2D,
        radiusMeters: Double
    ) async -> [GoogleVenueSpot] {
        let delta = max(radiusMeters, 1000) / 111_000
        struct Row: Decodable {
            let id: UUID; let name: String; let latitude: Double; let longitude: Double
            let address: String?; let photoUrl: String?
            let googlePlaceId: String?; let googleRating: Double?; let priceLevel: Int?
            enum CodingKeys: String, CodingKey {
                case id, name, latitude, longitude, address
                case photoUrl = "photo_url"; case googlePlaceId = "google_place_id"
                case googleRating = "google_rating"; case priceLevel = "price_level"
            }
        }

        let rows: [Row] = (try? await client
            .from("venues")
            .select("id, name, latitude, longitude, address, photo_url, google_place_id, google_rating, price_level")
            .gte("latitude",  value: center.latitude  - delta)
            .lte("latitude",  value: center.latitude  + delta)
            .gte("longitude", value: center.longitude - delta)
            .lte("longitude", value: center.longitude + delta)
            .limit(200)
            .execute()
            .value) ?? []

        return rows.compactMap { row in
            GoogleVenueSpot(
                id: row.googlePlaceId ?? row.id.uuidString,
                name: row.name,
                coordinate: CLLocationCoordinate2D(latitude: row.latitude, longitude: row.longitude),
                address: row.address,
                photoUrl: row.photoUrl,
                photoReference: nil,
                rating: row.googleRating,
                priceLevel: row.priceLevel
            )
        }
    }

    // MARK: - Public: fetch existing photo URLs from DB for a list of place IDs

    /// Returns a dict of [googlePlaceId: photoUrl] for venues already cached with a photo.
    /// Used to enrich Google API results with photo URLs we've already stored.
    func fetchExistingPhotoUrls(for placeIds: [String]) async -> [String: String] {
        guard !placeIds.isEmpty else { return [:] }
        struct Row: Decodable {
            let googlePlaceId: String
            let photoUrl: String?
            enum CodingKeys: String, CodingKey {
                case googlePlaceId = "google_place_id"
                case photoUrl      = "photo_url"
            }
        }
        let rows: [Row] = (try? await client
            .from("venues")
            .select("google_place_id, photo_url")
            .in("google_place_id", values: placeIds)
            .execute()
            .value) ?? []
        var result: [String: String] = [:]
        for row in rows {
            if let url = row.photoUrl, !url.isEmpty {
                result[row.googlePlaceId] = url
            }
        }
        if !result.isEmpty {
            print("[GooglePlaces] Found \(result.count)/\(placeIds.count) existing photo URLs in DB")
        }
        return result
    }

    // MARK: - Public: cache venue rows to DB

    func cacheVenuesToDB(_ spots: [GoogleVenueSpot], createdBy userId: UUID) async {
        guard !spots.isEmpty else { return }

        struct PlaceIdRow: Decodable {
            let googlePlaceId: String?
            enum CodingKeys: String, CodingKey { case googlePlaceId = "google_place_id" }
        }
        let placeIds = spots.map { $0.id }
        let existing: [PlaceIdRow] = (try? await client
            .from("venues")
            .select("google_place_id")
            .in("google_place_id", values: placeIds)
            .execute()
            .value) ?? []

        let existingIds = Set(existing.compactMap { $0.googlePlaceId })
        let newSpots = spots.filter { !existingIds.contains($0.id) }
        guard !newSpots.isEmpty else {
            print("[GooglePlaces] All \(spots.count) venues already in DB")
            return
        }

        print("[GooglePlaces] Inserting \(newSpots.count) new venues to DB")

        struct Insert: Encodable {
            let id: UUID; let name: String; let latitude: Double; let longitude: Double
            let address: String?; let googlePlaceId: String
            let googleRating: Double?; let priceLevel: Int?; let createdBy: UUID
            enum CodingKeys: String, CodingKey {
                case id, name, latitude, longitude, address
                case googlePlaceId = "google_place_id"
                case googleRating  = "google_rating"
                case priceLevel    = "price_level"
                case createdBy     = "created_by"
            }
        }

        let rows = newSpots.map {
            Insert(id: UUID(), name: $0.name,
                   latitude: $0.coordinate.latitude,
                   longitude: $0.coordinate.longitude,
                   address: $0.address,
                   googlePlaceId: $0.id,
                   googleRating: $0.rating,
                   priceLevel: $0.priceLevel,
                   createdBy: userId)
        }
        try? await client.from("venues")
            .upsert(rows, onConflict: "google_place_id", ignoreDuplicates: true)
            .execute()
    }

    // MARK: - Public: cache photos (fire-and-forget after DB insert)

    func cachePhotos(
        spots: [GoogleVenueSpot],
        onPhotoReady: @escaping @Sendable (String, String) -> Void
    ) async {
        let needsPhoto = spots.filter { $0.photoUrl == nil && $0.photoReference != nil }
        guard !needsPhoto.isEmpty else { return }
        let batch = Array(needsPhoto.prefix(12))
        print("[GooglePlaces] Caching \(batch.count)/\(needsPhoto.count) photos")

        // Limit concurrent downloads to 4 to avoid network saturation
        let maxConcurrent = 4
        await withTaskGroup(of: Void.self) { group in
            var active = 0
            for spot in batch {
                let spotId = spot.id
                guard let photoRef = spot.photoReference else { continue }
                if active >= maxConcurrent {
                    await group.next()
                    active -= 1
                }
                active += 1
                group.addTask {
                    if let url = await GooglePlacesService.shared.cachePhoto(
                        photoReference: photoRef, placeId: spotId) {
                        onPhotoReady(spotId, url)
                    }
                }
            }
        }
    }

    // MARK: - Public: search for capture picker (text query)

    func textSearch(query: String, center: CLLocationCoordinate2D, radiusMeters: Double) async -> [GoogleVenueSpot] {
        guard !apiKey.isEmpty else {
            print("[GooglePlaces] textSearch skipped — no API key")
            return []
        }
        print("[GooglePlaces] Text search: \"\(query)\"")

        let body: [String: Any] = [
            "textQuery": query,
            "locationBias": [
                "circle": [
                    "center": ["latitude": center.latitude, "longitude": center.longitude],
                    "radius": min(radiusMeters, 50000)
                ]
            ],
            "includedType": "restaurant",
            "maxResultCount": 20
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return [] }

        var req = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchText")!)
        req.httpMethod = "POST"
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue("places.id,places.displayName,places.location,places.formattedAddress,places.photos,places.rating,places.priceLevel",
                     forHTTPHeaderField: "X-Goog-FieldMask")

        let results = await executeSearch(req)
        print("[GooglePlaces] Text search returned \(results.count) results")
        return results
    }

    // MARK: - Public: Place Details (lazy, on pin tap)

    func fetchDetails(placeId: String) async -> VenueInfo? {
        if let cached = await fetchCachedDetails(placeId: placeId) {
            print("[GooglePlaces] Details cache HIT for \(placeId)")
            return cached
        }
        guard !apiKey.isEmpty else { return nil }
        print("[GooglePlaces] Details API call for \(placeId)")

        var req = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places/\(placeId)")!)
        req.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue("places.id,places.displayName,places.rating,places.priceLevel,places.photos,places.internationalPhoneNumber,places.websiteUri,places.regularOpeningHours",
                     forHTTPHeaderField: "X-Goog-FieldMask")

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let place = try? JSONDecoder().decode(GooglePlace.self, from: data) else { return nil }

        let info = venueInfo(from: place)
        await cacheDetails(placeId: placeId, place: place)
        return info
    }

    // MARK: - Public: download photo and cache to Supabase Storage

    func cachePhoto(photoReference: String, placeId: String) async -> String? {
        guard !apiKey.isEmpty, !photoReference.isEmpty, !placeId.isEmpty else { return nil }

        let photoUrl = "https://places.googleapis.com/v1/\(photoReference)/media?maxWidthPx=800&key=\(apiKey)"
        guard let url = URL(string: photoUrl),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else {
            print("[GooglePlaces] Photo download failed for \(placeId)")
            return nil
        }

        let compressed = image.nommScaled(toMaxDimension: 1200).jpegData(compressionQuality: 0.82) ?? data
        let path = "\(placeId).jpg"

        do {
            var opts = FileOptions()
            opts.contentType = "image/jpeg"
            opts.upsert = true
            try await client.storage.from("venue-photos").upload(path, data: compressed, options: opts)
            let publicUrl = try client.storage.from("venue-photos").getPublicURL(path: path).absoluteString

            try await client.from("venues")
                .update(["photo_url": publicUrl])
                .eq("google_place_id", value: placeId)
                .execute()

            print("[GooglePlaces] Photo cached for \(placeId)")
            return publicUrl
        } catch {
            print("[GooglePlaces] Photo cache error for \(placeId): \(error)")
            return nil
        }
    }

    // MARK: - Private: Google Nearby Search

    private func searchNearbyGoogle(center: CLLocationCoordinate2D, radiusMeters: Double) async -> [GoogleVenueSpot] {
        guard !apiKey.isEmpty else {
            print("[GooglePlaces] Nearby search skipped — no API key")
            return []
        }
        print("[GooglePlaces] Nearby search API call — center: (\(String(format: "%.4f", center.latitude)), \(String(format: "%.4f", center.longitude))), radius: \(Int(radiusMeters))m")

        let body: [String: Any] = [
            "includedTypes": ["restaurant", "cafe", "bar"],
            "maxResultCount": 20,
            "locationRestriction": [
                "circle": [
                    "center": ["latitude": center.latitude, "longitude": center.longitude],
                    "radius": min(radiusMeters, 50000)
                ]
            ]
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return [] }

        var req = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchNearby")!)
        req.httpMethod = "POST"
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue("places.id,places.displayName,places.location,places.formattedAddress,places.photos,places.rating,places.priceLevel",
                     forHTTPHeaderField: "X-Goog-FieldMask")

        return await executeSearch(req)
    }

    private func executeSearch(_ request: URLRequest) async -> [GoogleVenueSpot] {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            print("[GooglePlaces] Network request failed: \(error.localizedDescription)")
            print("[GooglePlaces] URL: \(request.url?.absoluteString ?? "nil")")
            return []
        }

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("[GooglePlaces] API error \(http.statusCode): \(body.prefix(300))")
            return []
        }

        guard let decoded = try? JSONDecoder().decode(GooglePlacesResponse.self, from: data) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            print("[GooglePlaces] JSON decode failed: \(body.prefix(300))")
            return []
        }

        return (decoded.places ?? []).compactMap { place in
            guard let loc = place.location else { return nil }
            return GoogleVenueSpot(
                id: place.id,
                name: place.displayName?.text ?? "Unknown",
                coordinate: CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude),
                address: place.formattedAddress,
                photoUrl: nil,
                photoReference: place.photos?.first?.name,
                rating: place.rating,
                priceLevel: priceLevelInt(place.priceLevel)
            )
        }
    }

    // MARK: - Private: cached detail lookup

    private func fetchCachedDetails(placeId: String) async -> VenueInfo? {
        let rows: [VenueDBRow]? = try? await client
            .from("venues")
            .select("id, photo_url, phone, website, google_rating, price_level, opening_hours, google_place_id")
            .eq("google_place_id", value: placeId)
            .limit(1)
            .execute()
            .value

        guard let row = rows?.first,
              row.phone != nil || row.website != nil else { return nil }
        return VenueInfo(row: row)
    }

    private func cacheDetails(placeId: String, place: GooglePlace) async {
        struct Update: Encodable {
            let phone: String?; let website: String?
            let googleRating: Double?; let priceLevel: Int?; let openingHours: OpeningHoursJSON?
            enum CodingKeys: String, CodingKey {
                case phone, website
                case googleRating = "google_rating"; case priceLevel = "price_level"
                case openingHours = "opening_hours"
            }
        }
        let hours: OpeningHoursJSON? = place.regularOpeningHours.map {
            OpeningHoursJSON(openNow: $0.openNow, weekdayDescriptions: $0.weekdayDescriptions ?? [])
        }
        try? await client.from("venues")
            .update(Update(
                phone: place.internationalPhoneNumber, website: place.websiteUri,
                googleRating: place.rating, priceLevel: priceLevelInt(place.priceLevel),
                openingHours: hours
            ))
            .eq("google_place_id", value: placeId)
            .execute()
    }

    // MARK: - Private: helpers

    private func venueInfo(from place: GooglePlace) -> VenueInfo {
        var info = VenueInfo()
        info.phone               = place.internationalPhoneNumber
        info.website             = place.websiteUri
        info.googleRating        = place.rating
        info.priceLevel          = priceLevelInt(place.priceLevel)
        info.isOpenNow           = place.regularOpeningHours?.openNow
        info.weekdayDescriptions = place.regularOpeningHours?.weekdayDescriptions ?? []
        return info
    }

    private func priceLevelInt(_ level: String?) -> Int? {
        switch level {
        case "PRICE_LEVEL_FREE":            return 0
        case "PRICE_LEVEL_INEXPENSIVE":     return 1
        case "PRICE_LEVEL_MODERATE":        return 2
        case "PRICE_LEVEL_EXPENSIVE":       return 3
        case "PRICE_LEVEL_VERY_EXPENSIVE":  return 4
        default:                            return nil
        }
    }
}
