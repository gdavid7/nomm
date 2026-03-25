import SwiftUI
import MapKit

struct MapView: View {
    @StateObject private var viewModel = MapViewModel()
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var appNav: AppNavigation
    @EnvironmentObject private var appDataStore: AppDataStore

    @State private var selectedAnnotation: AnnotatedVenuePin? = nil
    @State private var selectedMapFeature: MapFeature?
    @State private var capturePreviewAnnotation: AnnotatedVenuePin? = nil
    @State private var showVenuePicker = false
    @State private var captureVenue: VenueSelection? = nil
    @State private var showSettings = false
    @State private var showNuxDismissed = false
    @State private var poiVerificationTask: Task<Void, Never>? = nil
    @State private var pendingCaptureFromDetail: VenueSelection? = nil

    private var socialPins: [AnnotatedVenuePin] {
        viewModel.socialAnnotations(
            captures: appDataStore.captures,
            userLocation: viewModel.locationService.coordinate
        )
    }

    private var visibleDiscoveryPins: [DiscoveryPin] {
        viewModel.filteredDiscoveryPins(socialPins: socialPins)
    }

    var body: some View {
        ZStack {
            // ── Base map ─────────────────────────────────────────────────────────
            Map(position: $viewModel.cameraPosition, selection: $selectedMapFeature) {
                UserAnnotation {
                    NommUserDot()
                }

                ForEach(Array(socialPins.enumerated()), id: \.element.id) { index, annotation in
                    Annotation("", coordinate: annotation.coordinate) {
                        VenuePin(
                            annotation: annotation,
                            groups: appDataStore.groups,
                            staggerIndex: index
                        ) {
                            nommHaptic(.light)
                            selectedAnnotation = annotation
                        }
                    }
                    .annotationTitles(.hidden)
                }

                // Discovery pins (popular venues from all Nomm users)
                ForEach(visibleDiscoveryPins) { pin in
                    Annotation("", coordinate: pin.coordinate) {
                        DiscoveryPinView(pin: pin) {
                            nommHaptic(.light)
                            // Create a lightweight annotation for the tapped discovery pin
                            let annotation = AnnotatedVenuePin(
                                id: "disc_\(pin.venueId.uuidString)",
                                coordinate: pin.coordinate,
                                venueName: pin.venueName,
                                venueAddress: nil,
                                pins: [],
                                photoUrl: nil
                            )
                            selectedAnnotation = annotation
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(
                emphasis: .muted,
                pointsOfInterest: .including([.restaurant, .cafe, .bakery, .brewery, .foodMarket]),
                showsTraffic: false
            ))
            .ignoresSafeArea()
            .onMapCameraChange(frequency: .onEnd) { context in
                viewModel.onCameraChange(region: context.region)
                viewModel.checkNewCity(
                    center: context.region.center,
                    captures: appDataStore.captures
                )
            }
            .onChange(of: selectedMapFeature) { _, feature in
                // Cancel any in-flight verification to prevent stale results
                poiVerificationTask?.cancel()

                if let feature {
                    let name = feature.title ?? ""
                    let coord = feature.coordinate
                    poiVerificationTask = Task {
                        let mapItem = await viewModel.verifyFoodVenue(name: name, coordinate: coord)
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            if mapItem != nil {
                                nommHaptic(.light)
                                var annotation = viewModel.annotationForPOI(
                                    coord: coord,
                                    name: name,
                                    allCaptures: appDataStore.captures
                                )
                                if let cat = mapItem?.pointOfInterestCategory {
                                    annotation.categoryLabel = VenueEmoji.categoryName(for: cat)
                                }
                                capturePreviewAnnotation = annotation
                            } else {
                                capturePreviewAnnotation = nil
                                selectedMapFeature = nil
                            }
                        }
                    }
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        capturePreviewAnnotation = nil
                    }
                }
            }
            .task {
                if let user = authViewModel.currentUser {
                    viewModel.onAppear(userId: user.id)
                }
            }

            // ── Map vignette + warm tint ────────────────────────────────────────────
            ZStack {
                Color.nommOrange.opacity(0.08)
                // Warm vignette at edges — frames the map as "ours"
                RadialGradient(
                    colors: [.clear, .clear, Color.nommOrange.opacity(0.06), Color(.systemBackground).opacity(0.5)],
                    center: .center,
                    startRadius: 150,
                    endRadius: UIScreen.main.bounds.width * 0.8
                )
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // ── Top: group filter pills + settings avatar ─────────────────────────
            VStack {
                HStack(alignment: .center, spacing: 8) {
                    if !appDataStore.groups.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                FilterPill(
                                    title: "All",
                                    color: Color(.systemGray2),
                                    isSelected: viewModel.selectedGroupId == nil
                                ) {
                                    nommHaptic(.light)
                                    viewModel.selectedGroupId = nil
                                }
                                ForEach(appDataStore.groups) { group in
                                    FilterPill(
                                        title: group.name,
                                        color: Color(hex: group.colorHex),
                                        isSelected: viewModel.selectedGroupId == group.id
                                    ) {
                                        nommHaptic(.light)
                                        viewModel.selectedGroupId =
                                            viewModel.selectedGroupId == group.id ? nil : group.id
                                    }
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                        }
                    } else {
                        Button {
                            nommHaptic(.light)
                            appNav.selectedTab = 2
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "person.3.fill")
                                    .font(.caption2)
                                Text("Join a group")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(.white)
                            .background(Color.nommOrange, in: Capsule())
                            .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }

                    Button {
                        nommHaptic(.light)
                        showSettings = true
                    } label: {
                        InitialsAvatarView(
                            username: authViewModel.currentUser?.username ?? "?",
                            diameter: 36,
                            ringColor: .nommOrange,
                            avatarUrl: authViewModel.currentUser?.avatarUrl
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                // New city toast
                if let msg = viewModel.newCityMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.nommOrange)
                        Text(msg)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .padding(.top, 8)
                }

                Spacer()
            }

            // ── Initial sync loading state ───────────────────────────────────────
            if !appDataStore.isInitialSyncComplete && appDataStore.isSyncing {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text("loading your world...")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.6), in: Capsule())
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            // ── NUX overlay for first-time users ─────────────────────────────────
            if appDataStore.groups.isEmpty && appDataStore.isInitialSyncComplete && !showNuxDismissed {
                VStack {
                    Spacer()
                    VStack(spacing: 16) {
                        Text("nomm.")
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundStyle(Color.nommOrange)
                        Text("Join a group to see where\nyour friends are eating.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            nommHaptic(.light)
                            appNav.selectedTab = 2
                        } label: {
                            Text("Get started")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.nommOrange)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)

                        Button {
                            withAnimation { showNuxDismissed = true }
                        } label: {
                            Text("I'll explore first")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(28)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.2), radius: 16, x: 0, y: 8)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 120)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }

            // ── Capture preview strip (POI tap) ──────────────────────────────────
            VStack {
                Spacer()
                if let preview = capturePreviewAnnotation {
                    CapturePreviewStrip(
                        annotation: preview,
                        groups: appDataStore.groups,
                        userLocation: viewModel.locationService.coordinate,
                        onTap: {
                            capturePreviewAnnotation = nil
                            selectedMapFeature = nil
                            selectedAnnotation = preview
                        },
                        onCapture: {
                            capturePreviewAnnotation = nil
                            selectedMapFeature = nil
                            captureVenue = VenueSelection(
                                name: preview.venueName,
                                coordinate: preview.coordinate,
                                applePlaceId: nil,
                                address: preview.venueAddress,
                                existingVenueId: preview.venueId
                            )
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 148)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            // ── Ambient activity bar ─────────────────────────────────────────────
            VStack {
                Spacer()
                AmbientActivityBar(captures: appDataStore.captures)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 140)
            }

            // ── Bottom: centered capture FAB ──────────────────────────────────────
            VStack {
                Spacer()
                Button {
                    nommHaptic()
                    showVenuePicker = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(Color.nommOrange)
                        .clipShape(Circle())
                        .shadow(color: Color.nommOrange.opacity(0.55), radius: 14, x: 0, y: 4)
                }
                .accessibilityLabel("Capture a restaurant")
                .padding(.bottom, 72)
            }
        }

        // ── Venue picker (FAB) ────────────────────────────────────────────────────
        .sheet(isPresented: $showVenuePicker) {
            VenuePickerSheet(userLocation: viewModel.locationService.coordinate) { selection in
                captureVenue = selection
            }
        }

        // ── Capture details ───────────────────────────────────────────────────────
        .sheet(item: $captureVenue) { venue in
            if let user = authViewModel.currentUser {
                CaptureDetailsSheet(
                    selection: venue,
                    userId: user.id,
                    username: user.username,
                    avatarUrl: user.avatarUrl,
                    groups: appDataStore.groups,
                    userLocation: viewModel.locationService.coordinate
                ) { newPin in
                    let lc = LocalCapture(
                        id: newPin.id, venueId: newPin.venueId, userId: newPin.userId,
                        username: newPin.username, avatarUrl: newPin.avatarUrl,
                        emojiRating: newPin.emojiRating, note: newPin.note,
                        photoUrl: newPin.photoUrl, visitedAt: newPin.visitedAt,
                        groupIds: newPin.groupIds,
                        groupColor: appDataStore.groups.first { newPin.groupIds.contains($0.id) }?.colorHex ?? "FF6B35",
                        groupName: appDataStore.groups.first { newPin.groupIds.contains($0.id) }?.name ?? "Group",
                        latitude: newPin.coordinate.latitude,
                        longitude: newPin.coordinate.longitude,
                        venueName: newPin.venueName
                    )
                    appDataStore.addCapture(lc)
                    appNav.groupFeedNeedsRefresh = true
                    captureVenue = nil
                }
            }
        }

        // ── Pin/POI tap sheet ─────────────────────────────────────────────────────
        .sheet(item: $selectedAnnotation) { annotation in
            VenueDetailSheet(
                annotation: annotation,
                groups: appDataStore.groups,
                userLocation: viewModel.locationService.coordinate,
                onCaptureSelected: { selection in
                    pendingCaptureFromDetail = selection
                    selectedAnnotation = nil
                },
                currentUserId: authViewModel.currentUser?.id,
                onCaptureDeleted: { captureId in
                    selectedAnnotation = nil
                    Task {
                        try? await appDataStore.deleteCapture(captureId: captureId)
                        appNav.groupFeedNeedsRefresh = true
                    }
                }
            )
        }

        // ── Settings ─────────────────────────────────────────────────────────────
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }

        // ── Deferred capture from venue detail sheet ────────────────────────────
        .onChange(of: selectedAnnotation) { _, annotation in
            if annotation == nil, let pending = pendingCaptureFromDetail {
                pendingCaptureFromDetail = nil
                captureVenue = pending
            }
        }

        // ── Tab re-select refresh ─────────────────────────────────────────────────
        .onChange(of: appNav.mapNeedsRefresh) { _, needs in
            guard needs else { return }
            appNav.mapNeedsRefresh = false
            viewModel.locationService.requestFreshLocation()
            viewModel.refreshDiscoveryPins()
            if let coord = viewModel.locationService.coordinate {
                withAnimation {
                    viewModel.cameraPosition = .region(MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                    ))
                }
            }
        }

        // ── Cross-tab jump from group activity feed ───────────────────────────────
        .onChange(of: appNav.jumpToCaptureId) { _, captureId in
            guard let captureId else { return }
            guard let capture = appDataStore.captures.first(where: { $0.id == captureId }) else { return }
            let coord = CLLocationCoordinate2D(latitude: capture.latitude, longitude: capture.longitude)
            withAnimation {
                viewModel.cameraPosition = .region(MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
            }
            if let ann = socialPins.first(where: { $0.pins.contains { $0.id == captureId } }) {
                selectedAnnotation = ann
            }
            appNav.jumpToCaptureId = nil
        }
    }
}

// MARK: - Capture preview card (shown when Apple POI tapped — bigger, warmer)

private struct CapturePreviewStrip: View {
    let annotation: AnnotatedVenuePin
    let groups: [GroupDTO]
    let userLocation: CLLocationCoordinate2D?
    let onTap: () -> Void
    let onCapture: () -> Void

    private var isNearby: Bool {
        guard let loc = userLocation else { return false }
        return annotation.coordinate.distance(to: loc) <= CaptureViewModel.maxCaptureDistance
    }

    private var distanceText: String? {
        guard let loc = userLocation else { return nil }
        let dist = annotation.coordinate.distance(to: loc)
        return dist < 1000
            ? String(format: "%.0f m away", dist)
            : String(format: "%.1f km away", dist / 1000)
    }

    private var ringColor: Color? {
        let ids = Set(annotation.pins.flatMap { $0.groupIds })
        return groups.first(where: { ids.contains($0.id) }).map { Color(hex: $0.colorHex) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top: venue name + emoji
            HStack(spacing: 12) {
                // Emoji circle
                Text(annotation.displayEmoji)
                    .font(.system(size: 28))
                    .frame(width: 52, height: 52)
                    .background(Color.nommOrange.opacity(0.12))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(annotation.venueName)
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .foregroundStyle(.primary)

                    if let dist = distanceText {
                        Text(dist)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Social proof OR capture CTA
            if !annotation.pins.isEmpty {
                // Friends who've been here
                HStack(spacing: 8) {
                    HStack(spacing: -8) {
                        ForEach(annotation.pins.prefix(4)) { pin in
                            InitialsAvatarView(
                                username: pin.username,
                                diameter: 26,
                                ringColor: ringColor,
                                avatarUrl: pin.avatarUrl
                            )
                        }
                    }
                    let n = annotation.pins.count
                    Text("\(n) \(n == 1 ? "friend" : "friends") captured this")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
                .contentShape(Rectangle())
                .onTapGesture { onTap() }
            } else if isNearby {
                // No captures + nearby — big capture CTA
                Button {
                    nommHaptic()
                    onCapture()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.subheadline.weight(.bold))
                        Text("Capture this spot")
                            .font(.subheadline.weight(.bold))
                        Text("\u{1F4CD}")
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .foregroundStyle(.white)
                    .background(Color.nommOrange)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            } else {
                // No captures + too far — show "View details" link
                HStack {
                    Text("View details")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.nommOrange)
                    Spacer()
                    if let dist = distanceText {
                        Text(dist)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.2), radius: 16, x: 0, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture { onTap() }  // always tappable — opens venue detail
    }
}

// MARK: - Floating filter pill

private struct FilterPill: View {
    let title: String
    let color: Color
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? .white : .primary)
                .background {
                    if isSelected {
                        Capsule().fill(color)
                    } else {
                        Capsule().fill(.regularMaterial)
                    }
                }
                .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Custom user location dot (larger, pulsing, prominent)

private struct NommUserDot: View {
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: CGFloat = 0.5

    var body: some View {
        ZStack {
            // Outer pulse ring
            Circle()
                .fill(Color.nommOrange.opacity(0.15))
                .frame(width: 44, height: 44)
                .scaleEffect(pulseScale)
                .opacity(pulseOpacity)
                .onAppear {
                    withAnimation(.easeOut(duration: 2.0).repeatForever(autoreverses: false)) {
                        pulseScale = 2.0
                        pulseOpacity = 0
                    }
                }

            // Inner glow
            Circle()
                .fill(Color.nommOrange.opacity(0.25))
                .frame(width: 24, height: 24)

            // Core dot
            Circle()
                .fill(Color.nommOrange)
                .frame(width: 16, height: 16)
            Circle()
                .strokeBorder(.white, lineWidth: 2.5)
                .frame(width: 16, height: 16)
        }
        .shadow(color: Color.nommOrange.opacity(0.4), radius: 6, x: 0, y: 2)
        .accessibilityLabel("Your location")
    }
}

// MARK: - Ambient activity bar (shows recent capture activity, auto-dismisses)

private struct AmbientActivityBar: View {
    let captures: [LocalCapture]
    @State private var isVisible = true

    /// Only show if there's a capture in the last 6 hours
    private var recentActivity: (count: Int, latestUser: String?, timeAgo: String?)? {
        guard isVisible else { return nil }
        let sixHoursAgo = Date(timeIntervalSinceNow: -21_600)
        let recent = captures.filter { $0.visitedAt > sixHoursAgo }
        guard !recent.isEmpty else { return nil }
        let latest = recent.first
        return (
            count: recent.count,
            latestUser: latest?.username,
            timeAgo: latest.map { nommRelativeTimestamp($0.visitedAt) }
        )
    }

    var body: some View {
        if let activity = recentActivity {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.nommOrange)
                    .frame(width: 6, height: 6)

                if let user = activity.latestUser, let time = activity.timeAgo {
                    Text("\(user) captured \(time)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    if activity.count > 1 {
                        Text("\u{00B7} \(activity.count) recent")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button {
                    withAnimation(.easeOut(duration: 0.2)) { isVisible = false }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 3)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .onAppear {
                // Auto-dismiss after 8 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    withAnimation(.easeOut(duration: 0.3)) { isVisible = false }
                }
            }
        }
    }
}
