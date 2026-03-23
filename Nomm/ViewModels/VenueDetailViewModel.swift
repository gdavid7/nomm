import Foundation
import CoreLocation

@MainActor
final class VenueDetailViewModel: ObservableObject {
    @Published var info: VenueInfo? = nil
    @Published var isLoading = false

    /// For venues with a Google Place ID (captured or from viewport search).
    /// Calls Place Details for phone/website/hours, caches to DB.
    func load(googlePlaceId: String) async {
        isLoading = true
        info = await GooglePlacesService.shared.fetchDetails(placeId: googlePlaceId)
        isLoading = false
    }

    /// For venues without a Google Place ID (manual entries, legacy data).
    /// We have no external source to enrich from — show what we have.
    func loadFromDB(venueId: UUID) async {
        isLoading = true
        // Read whatever we have cached in the venues table
        struct Row: Decodable {
            let photoUrl: String?
            let phone: String?
            let website: String?
            let googleRating: Double?
            let priceLevel: Int?
            let openingHours: OpeningHoursJSON?
            enum CodingKeys: String, CodingKey {
                case photoUrl = "photo_url"
                case phone, website
                case googleRating = "google_rating"
                case priceLevel   = "price_level"
                case openingHours = "opening_hours"
            }
        }
        let rows: [Row]? = try? await SupabaseService.shared.client
            .from("venues")
            .select("photo_url, phone, website, google_rating, price_level, opening_hours")
            .eq("id", value: venueId)
            .limit(1)
            .execute()
            .value

        if let row = rows?.first {
            var v = VenueInfo()
            v.photoUrl            = row.photoUrl
            v.phone               = row.phone
            v.website             = row.website
            v.googleRating        = row.googleRating
            v.priceLevel          = row.priceLevel
            v.isOpenNow           = row.openingHours?.openNow
            v.weekdayDescriptions = row.openingHours?.weekdayDescriptions ?? []
            info = v
        }
        isLoading = false
    }
}
