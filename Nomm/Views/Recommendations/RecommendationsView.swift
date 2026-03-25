import SwiftUI
import MapKit

struct RecommendationsView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var appNav: AppNavigation
    @EnvironmentObject private var appDataStore: AppDataStore

    @StateObject private var recVM = RecommendationViewModel()
    @State private var showSettings = false

    // MARK: - Personal stats (computed from AppDataStore)

    private var myCaptures: [LocalCapture] {
        appDataStore.captures.filter { $0.userId == authViewModel.currentUser?.id }
    }

    private var totalCount: Int { myCaptures.count }

    private var thisMonthCount: Int {
        let cal = Calendar.current
        let now = Date()
        return myCaptures.filter { cal.isDate($0.visitedAt, equalTo: now, toGranularity: .month) }.count
    }

    private var uniqueVenueCount: Int { Set(myCaptures.map { $0.venueId }).count }

    private var uniqueVenues: [LocalCapture] {
        var seen = Set<UUID>()
        return myCaptures.filter { seen.insert($0.venueId).inserted }
    }

    private var averageBites: Double? {
        let ratings = myCaptures
            .compactMap { $0.emojiRating }
            .compactMap { Int($0) }
            .filter { (1...5).contains($0) }
        guard !ratings.isEmpty else { return nil }
        return Double(ratings.reduce(0, +)) / Double(ratings.count)
    }

    private var topVenues: [(name: String, count: Int)] {
        Dictionary(grouping: myCaptures, by: { $0.venueName })
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
            .prefix(5)
            .map { $0 }
    }

    private var mapRegion: MKCoordinateRegion {
        // Use the densest cluster of captures (median-based) to avoid
        // far-away outliers stretching the region to be useless.
        let lats = myCaptures.map { $0.latitude }.sorted()
        let lons = myCaptures.map { $0.longitude }.sorted()
        guard !lats.isEmpty, !lons.isEmpty else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.006),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        }

        // Use interquartile range to ignore outliers (trips to other cities)
        let q1 = lats.count / 4
        let q3 = lats.count * 3 / 4
        let coreLats = Array(lats[q1...q3])
        let coreLons = Array(lons[q1...q3])

        let minLat = coreLats.first ?? lats[0]
        let maxLat = coreLats.last ?? lats[lats.count - 1]
        let minLon = coreLons.first ?? lons[0]
        let maxLon = coreLons.last ?? lons[lons.count - 1]

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.3, 0.008),
                longitudeDelta: max((maxLon - minLon) * 1.3, 0.008)
            )
        )
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                profileHeader
                    .padding(.top, 8)

                if !appDataStore.isInitialSyncComplete && appDataStore.isSyncing && myCaptures.isEmpty {
                    ProgressView()
                        .padding(.top, 40)
                } else {
                    // Recommendations section (always show, even if empty)
                    recommendationsSection

                    // Personal stats below
                    if !myCaptures.isEmpty {
                        miniMapSection
                        if averageBites != nil { vibeSection }
                        if !topVenues.isEmpty { topSpotsSection }
                        recentVisitsSection
                    } else {
                        emptyContent
                    }
                }

                Spacer(minLength: 80)
            }
        }
        .navigationTitle("My Nomm")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    nommHaptic(.light)
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(authViewModel)
                .environmentObject(appDataStore)
        }
        .refreshable {
            if let user = authViewModel.currentUser {
                await appDataStore.forceSync(userId: user.id)
                await recVM.fetch(userId: user.id, userLocation: nil)
            }
        }
        .task {
            guard let user = authViewModel.currentUser else { return }
            await recVM.fetch(userId: user.id, userLocation: nil)
        }
    }

    // MARK: - Recommendations

    @ViewBuilder
    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Recommended for you")
                .padding(.horizontal, 20)

            if recVM.isLoading && recVM.recommendations.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(Color.nommOrange)
                    Spacer()
                }
                .padding(.vertical, 20)
            } else if recVM.recommendations.isEmpty {
                VStack(spacing: 10) {
                    Text("No recommendations yet")
                        .font(.subheadline.weight(.semibold))
                    Text("Join groups and your friends' favorites\nwill show up here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(recVM.recommendations) { rec in
                            RecommendationCard(rec: rec) {
                                // Navigate to map and show this venue
                                nommHaptic(.light)
                                // Find a capture at this venue to jump to
                                if let capture = appDataStore.captures.first(where: { $0.venueId == rec.venueId }) {
                                    appNav.jumpToCaptureId = capture.id
                                }
                                appNav.selectedTab = 1
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    // MARK: - Profile Header

    private var profileHeader: some View {
        VStack(spacing: 16) {
            if let user = authViewModel.currentUser {
                InitialsAvatarView(
                    username: user.username,
                    diameter: 80,
                    avatarUrl: user.avatarUrl
                )

                Text("@\(user.username)")
                    .font(.system(size: 22, weight: .black, design: .rounded))

                HStack(spacing: 0) {
                    profileStat(value: "\(totalCount)", label: "captures")
                    Rectangle()
                        .fill(Color(.systemGray4))
                        .frame(width: 1, height: 28)
                    profileStat(value: "\(uniqueVenueCount)", label: "spots")
                    Rectangle()
                        .fill(Color(.systemGray4))
                        .frame(width: 1, height: 28)
                    profileStat(value: "\(thisMonthCount)", label: "this month")
                }
                .padding(.vertical, 14)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 20)
            }
        }
    }

    private func profileStat(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(Color.nommOrange)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Mini-map

    private var miniMapSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your spots")
                .padding(.horizontal, 20)

            Map(position: .constant(.region(mapRegion)), interactionModes: []) {
                ForEach(Array(uniqueVenues.prefix(100))) { capture in
                    Annotation("", coordinate: CLLocationCoordinate2D(
                        latitude: capture.latitude,
                        longitude: capture.longitude
                    )) {
                        Circle()
                            .fill(Color.nommOrange)
                            .frame(width: 10, height: 10)
                            .shadow(color: Color.nommOrange.opacity(0.5), radius: 3)
                    }
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .bottomTrailing) {
                Button {
                    nommHaptic(.light)
                    appNav.selectedTab = 1
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "map")
                        Text("Open map")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(10)
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Your Vibe

    private var vibeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your average")
            HStack(spacing: 16) {
                if let avg = averageBites {
                    Text(String(format: "%.1f", avg))
                        .font(.system(size: 44, weight: .black, design: .rounded))
                        .foregroundStyle(Color.nommOrange)
                    VStack(alignment: .leading, spacing: 6) {
                        BitesDisplay(rating: "\(Int(avg.rounded()))", size: 12)
                        let count = myCaptures
                            .compactMap { $0.emojiRating }
                            .compactMap { Int($0) }
                            .filter { (1...5).contains($0) }
                            .count
                        Text("\(count) rated")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Top Spots

    private var topSpotsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your top spots")
            VStack(spacing: 0) {
                ForEach(Array(topVenues.enumerated()), id: \.offset) { index, venue in
                    Button {
                        nommHaptic(.light)
                        if let capture = myCaptures.first(where: { $0.venueName == venue.name }) {
                            appNav.jumpToCaptureId = capture.id
                            appNav.selectedTab = 1
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Text("\(index + 1)")
                                .font(.system(size: 13, weight: .black, design: .rounded))
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            Text(venue.name)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(venue.count)\u{00D7}")
                                .font(.subheadline.weight(.black))
                                .foregroundStyle(Color.nommOrange)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                    if index < topVenues.count - 1 {
                        Divider().padding(.leading, 50)
                    }
                }
            }
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Recent Visits

    private var recentVisitsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Recent visits")
            VStack(spacing: 0) {
                ForEach(myCaptures.prefix(15), id: \.id) { capture in
                    Button {
                        nommHaptic(.light)
                        appNav.jumpToCaptureId = capture.id
                        appNav.selectedTab = 1
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(capture.venueName)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(capture.visitedAt, style: .relative)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let rating = capture.emojiRating {
                                BitesDisplay(rating: rating, size: 8)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    if capture.id != myCaptures.prefix(15).last?.id {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Empty State

    private var emptyContent: some View {
        VStack(spacing: 16) {
            Text("\u{1F37D}\u{FE0F}")
                .font(.system(size: 64))
            Text("your food story starts here")
                .font(.system(size: 22, weight: .black, design: .rounded))
            Text("Capture your first spot and\nwe'll track your vibe.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                nommHaptic(.light)
                appNav.selectedTab = 1
            } label: {
                Text("Go capture something")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Color.nommOrange)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 40)
            .padding(.top, 8)
        }
        .padding(.top, 20)
    }
}

// MARK: - Section Header

private struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 17, weight: .black, design: .rounded))
    }
}

// MARK: - Recommendation Card

private struct RecommendationCard: View {
    let rec: VenueRecommendation
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                // Friend avatars
                HStack(spacing: -8) {
                    ForEach(rec.friends.prefix(4)) { friend in
                        InitialsAvatarView(
                            username: friend.username,
                            diameter: 28,
                            avatarUrl: friend.avatarUrl
                        )
                    }
                    if rec.friendCount > 4 {
                        ZStack {
                            Circle().fill(Color(.darkGray))
                            Text("+\(rec.friendCount - 4)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                    }
                }

                // Venue name
                Text(rec.venueName)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                // Rating + friend count
                HStack(spacing: 6) {
                    if let avg = rec.averageRating {
                        BitesDisplay(rating: "\(Int(avg.rounded()))", size: 7)
                    } else if let emoji = rec.topEmoji {
                        Text(emoji).font(.caption)
                    }
                    Text("\(rec.friendCount) \(rec.friendCount == 1 ? "friend" : "friends")")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                // Distance
                if let dist = rec.distance {
                    Text(dist < 1000
                         ? String(format: "%.0f m", dist)
                         : String(format: "%.1f km", dist / 1000))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.nommOrange)
                }

                // Recency
                Text(nommRelativeTimestamp(rec.lastVisited))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(width: 160, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
