import Foundation

// MARK: - DB row (decoded from Supabase venues table)

struct VenueDBRow: Decodable {
    let id: UUID
    let photoUrl: String?
    let phone: String?
    let website: String?
    let googleRating: Double?
    let priceLevel: Int?
    let openingHours: OpeningHoursJSON?
    let googlePlaceId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case photoUrl      = "photo_url"
        case phone, website
        case googleRating  = "google_rating"
        case priceLevel    = "price_level"
        case openingHours  = "opening_hours"
        case googlePlaceId = "google_place_id"
    }
}

// MARK: - Opening hours (stored as JSONB, snake_case keys)

struct OpeningHoursJSON: Codable {
    let openNow: Bool?
    let weekdayDescriptions: [String]

    enum CodingKeys: String, CodingKey {
        case openNow              = "open_now"
        case weekdayDescriptions  = "weekday_descriptions"
    }
}

// MARK: - Flat view-layer struct used by VenueDetailViewModel + sheets

struct VenueInfo {
    var photoUrl: String?
    var phone: String?
    var website: String?
    var googleRating: Double?
    var priceLevel: Int?
    var isOpenNow: Bool?
    var weekdayDescriptions: [String] = []

    init() {}

    init(row: VenueDBRow) {
        photoUrl             = row.photoUrl
        phone                = row.phone
        website              = row.website
        googleRating         = row.googleRating
        priceLevel           = row.priceLevel
        isOpenNow            = row.openingHours?.openNow
        weekdayDescriptions  = row.openingHours?.weekdayDescriptions ?? []
    }
}
