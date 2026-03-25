import MapKit

/// Maps venue categories to appropriate emojis.
/// Used across pins, venue picker, preview strips, etc.
enum VenueEmoji {
    /// Get emoji for an MKPointOfInterestCategory.
    static func emoji(for category: MKPointOfInterestCategory?) -> String {
        guard let category else { return "\u{1F37D}\u{FE0F}" } // 🍽️
        switch category {
        case .cafe:       return "\u{2615}"       // ☕
        case .bakery:     return "\u{1F9C1}"       // 🧁
        case .brewery:    return "\u{1F37A}"       // 🍺
        case .nightlife:  return "\u{1F378}"       // 🍸
        case .winery:     return "\u{1F377}"       // 🍷
        case .foodMarket: return "\u{1F6D2}"       // 🛒
        case .restaurant: return "\u{1F374}"       // 🍴
        default:          return "\u{1F37D}\u{FE0F}" // 🍽️
        }
    }

    /// Convert MKPointOfInterestCategory to a human-readable name.
    static func categoryName(for category: MKPointOfInterestCategory) -> String {
        switch category {
        case .restaurant: return "Restaurant"
        case .cafe:       return "Cafe"
        case .bakery:     return "Bakery"
        case .brewery:    return "Brewery"
        case .nightlife:  return "Bar"
        case .winery:     return "Winery"
        case .foodMarket: return "Food Market"
        default:          return "Restaurant"
        }
    }

    /// Get emoji for a string category label (from VenueInfo.category).
    static func emoji(forLabel label: String?) -> String {
        guard let label = label?.lowercased() else { return "\u{1F37D}\u{FE0F}" }
        if label.contains("cafe") || label.contains("coffee") { return "\u{2615}" }
        if label.contains("bakery")  { return "\u{1F9C1}" }
        if label.contains("brewery") { return "\u{1F37A}" }
        if label.contains("bar") || label.contains("nightlife") { return "\u{1F378}" }
        if label.contains("winery") || label.contains("wine")   { return "\u{1F377}" }
        if label.contains("market")  { return "\u{1F6D2}" }
        return "\u{1F374}" // 🍴 default restaurant
    }
}
