import SwiftUI
import MapKit

struct MapView: View {
    @StateObject private var viewModel = MapViewModel()
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var appNav: AppNavigation

    // Pin tap destination
    @State private var selectedAnnotation: AnnotatedVenuePin? = nil

    // Existing capture / settings flow
    @State private var showVenuePicker = false
    @State private var captureVenue: VenueSelection? = nil
    @State private var showSettings = false
    @State private var showNuxDismissed = false

    var body: some View {
        ZStack {
            // ── Base map ─────────────────────────────────────────────────────────
            Map(position: $viewModel.cameraPosition) {
                UserAnnotation()

                ForEach(Array(viewModel.allAnnotatedPins.enumerated()), id: \.element.id) { index, annotation in
                    Annotation("", coordinate: annotation.coordinate) {
                        VenuePin(
                            annotation: annotation,
                            groups: viewModel.groups,
                            staggerIndex: index
                        ) {
                            nommHaptic(.light)
                            selectedAnnotation = annotation
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(
                elevation: .flat,
                pointsOfInterest: .excludingAll,
                showsTraffic: false
            ))
            .ignoresSafeArea()
            .onMapCameraChange(frequency: .onEnd) { context in
                viewModel.scheduleVenueSearch(for: context.region)
            }
            .task {
                if let user = authViewModel.currentUser {
                    await viewModel.onAppear(userId: user.id)
                }
            }

            // ── Top: group filter pills + settings avatar ─────────────────────────
            VStack {
                HStack(alignment: .center, spacing: 8) {
                    if !viewModel.groups.isEmpty {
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
                                ForEach(viewModel.groups) { group in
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
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                Spacer()
            }

            // ── Loading / retry indicator ──────────────────────────────────────────
            if viewModel.isLoading {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text("Finding spots…")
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

            if viewModel.fetchFailed {
                VStack {
                    Spacer()
                    Button {
                        Task {
                            await viewModel.fetchCaptures()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                            Text("Tap to retry")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.red.opacity(0.7), in: Capsule())
                    }
                    .padding(.bottom, 120)
                }
                .transition(.opacity)
            }

            // ── NUX overlay for first-time users (0 groups) ─────────────────────
            if viewModel.groups.isEmpty && !viewModel.isLoading && !showNuxDismissed {
                VStack {
                    Spacer()
                    VStack(spacing: 16) {
                        Text("👋")
                            .font(.system(size: 48))
                        Text("Welcome to Nomm!")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                        Text("Join a group to see where\nyour friends are eating.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 12) {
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
                        }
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
                .padding(.bottom, 72)
            }
        }

        // ── Venue picker (FAB) ────────────────────────────────────────────────────
        .sheet(isPresented: $showVenuePicker) {
            VenuePickerSheet(userLocation: viewModel.locationService.coordinate) { selection in
                captureVenue = selection
            }
        }

        // ── Capture details (from FAB picker OR "Capture this spot" pin tap) ─────
        .sheet(item: $captureVenue) { venue in
            if let user = authViewModel.currentUser {
                CaptureDetailsSheet(
                    selection: venue,
                    userId: user.id,
                    username: user.username,
                    avatarUrl: user.avatarUrl,
                    groups: viewModel.groups
                ) { newPin in
                    viewModel.addPin(newPin)
                    captureVenue = nil
                }
            }
        }

        // ── Pin tap sheet ─────────────────────────────────────────────────────────
        .sheet(item: $selectedAnnotation) { annotation in
            VenueDetailSheet(
                annotation: annotation,
                groups: viewModel.groups,
                userLocation: viewModel.locationService.coordinate,
                onCaptureSelected: { selection in
                    selectedAnnotation = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        captureVenue = selection
                    }
                },
                currentUserId: authViewModel.currentUser?.id,
                onCaptureDeleted: { captureId in
                    selectedAnnotation = nil
                    Task { try? await viewModel.deleteCapture(captureId: captureId) }
                }
            )
        }

        // ── Settings ─────────────────────────────────────────────────────────────
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }

        // ── Re-sync data when returning to map tab ───────────────────────────────
        .onChange(of: appNav.selectedTab) { _, tab in
            if tab == 1, let user = authViewModel.currentUser {
                Task {
                    async let g: () = viewModel.fetchGroups(userId: user.id)
                    async let c: () = viewModel.fetchCaptures()
                    await (g, c)
                }
            }
        }

        // ── Tab re-select refresh ───────────────────────────────────────────────────
        .onChange(of: appNav.mapNeedsRefresh) { _, needs in
            guard needs else { return }
            appNav.mapNeedsRefresh = false
            viewModel.locationService.requestFreshLocation()
            if let coord = viewModel.locationService.coordinate {
                withAnimation {
                    viewModel.cameraPosition = .region(MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                    ))
                }
            }
            Task { await viewModel.fetchCaptures() }
        }

        // ── Cross-tab jump from group activity feed ───────────────────────────────
        .onChange(of: appNav.jumpToCaptureId) { _, captureId in
            guard let captureId else { return }
            guard let annotation = viewModel.allAnnotatedPins.first(where: {
                $0.pins.contains { $0.id == captureId }
            }) else { return }
            withAnimation {
                viewModel.cameraPosition = .region(MKCoordinateRegion(
                    center: annotation.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
            }
            selectedAnnotation = annotation
            appNav.jumpToCaptureId = nil
        }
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
