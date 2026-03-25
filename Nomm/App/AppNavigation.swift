import SwiftUI

/// Shared navigation state threaded through the app via @EnvironmentObject.
/// Lets any view (e.g. the group activity feed) switch tabs and focus a map pin.
///
/// Tab layout (Snapchat-style): ForYou(0) | Map(1) | Groups(2)
/// Map is home — the app opens here.
@MainActor
final class AppNavigation: ObservableObject {
    @Published var selectedTab: Int = 1          // 0 = For You, 1 = Map, 2 = Groups
    @Published var jumpToCaptureId: UUID? = nil  // set to fly to a pin on the map
    @Published var mapNeedsRefresh = false       // set to re-fetch captures on map
    @Published var groupsNavPath = NavigationPath()  // tracks Groups tab nav depth
    @Published var deepLinkJoinCode: String? = nil  // set by nomm://join/{code} deep links
    @Published var groupFeedNeedsRefresh = false    // set after a capture or delete
    @Published var showGroupSetup = false             // post-signup: guide to first group
    @Published var toastMessage: String? = nil          // lightweight network error toast
}
