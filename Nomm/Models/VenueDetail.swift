import Foundation

// MARK: - Opening hours (stored as JSONB)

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
    var priceLevel: Int?
    var isOpenNow: Bool?
    var weekdayDescriptions: [String] = []
    var category: String?       // human-readable category e.g. "Sushi Restaurant"
    var address: String?        // full address from MapKit

    init() {}
}
