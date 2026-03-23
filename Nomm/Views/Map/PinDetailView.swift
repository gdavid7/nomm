import SwiftUI
import MapKit

// MARK: - Unified venue detail sheet (both captured and uncaptured)

struct VenueDetailSheet: View {
    let annotation: AnnotatedVenuePin
    let groups: [GroupDTO]
    let userLocation: CLLocationCoordinate2D?
    let onCaptureSelected: (VenueSelection) -> Void
    var currentUserId: UUID? = nil
    var onCaptureDeleted: ((UUID) -> Void)? = nil

    @StateObject private var vm = VenueDetailViewModel()
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var currentPage = 0

    private var distanceToVenue: CLLocationDistance? {
        userLocation.map { annotation.coordinate.distance(to: $0) }
    }

    private var isNearby: Bool {
        guard let d = distanceToVenue else { return false }
        return d <= CaptureViewModel.maxCaptureDistance
    }

    private var uniquePins: [CapturePin] {
        var seen = Set<UUID>()
        return annotation.pins.filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {

                // ── Photo header ──────────────────────────────────────────────
                photoHeader

                // ── Venue info ────────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 10) {

                    // Name + open in Maps
                    Button { openInMaps() } label: {
                        HStack(spacing: 6) {
                            Text(annotation.venueName)
                                .font(.system(size: 24, weight: .black, design: .rounded))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(Color.nommOrange)
                        }
                    }
                    .buttonStyle(.plain)

                    if let addr = annotation.venueAddress {
                        Text(addr)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    // Social-friendly info: only open/closed status (no star ratings, no price, no phone, no website)
                    if let open = vm.info?.isOpenNow {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(open ? Color.green : Color.red)
                                .frame(width: 7, height: 7)
                            Text(open ? "Open now" : "Closed")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(open ? .green : .red)
                        }
                    }

                    // Capture count as social proof
                    if !uniquePins.isEmpty {
                        Text("\(uniquePins.count) friend\(uniquePins.count == 1 ? "" : "s") captured this")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 16)

                Divider()

                // ── Friends section ───────────────────────────────────────────
                VStack(alignment: .leading, spacing: 12) {
                    Text("Friends who've been here")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 20)
                        .padding(.top, 16)

                    if uniquePins.isEmpty {
                        VStack(spacing: 16) {
                            Text("No captures yet — be the first 🍽")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)

                            if isNearby {
                                Button {
                                    nommHaptic()
                                    onCaptureSelected(VenueSelection(
                                        name: annotation.venueName,
                                        coordinate: annotation.coordinate,
                                        googlePlaceId: annotation.googlePlaceId,
                                        address: annotation.venueAddress,
                                        existingVenueId: annotation.venueId
                                    ))
                                } label: {
                                    Text("Capture this spot")
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 52)
                                        .background(Color.nommOrange)
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                        .shadow(color: Color.nommOrange.opacity(0.4), radius: 10, x: 0, y: 4)
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 20)
                            } else {
                                Label(
                                    distanceToVenue.map { "You're \(Int($0.rounded()))m away — get closer to capture" }
                                        ?? "Enable location to capture this spot",
                                    systemImage: "location.slash"
                                )
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                            }
                        }
                        .padding(.vertical, 16)
                    } else if uniquePins.count == 1 {
                        CaptureCard(pin: uniquePins[0], groups: groups, staggerIndex: 0,
                                    currentUserId: currentUserId) {
                            onCaptureDeleted?(uniquePins[0].id)
                            dismiss()
                        }
                        .padding(.horizontal, 16)
                    } else {
                        // Swipeable capture card carousel with tracked page dots
                        VStack(spacing: 8) {
                            TabView(selection: $currentPage) {
                                ForEach(Array(uniquePins.enumerated()), id: \.element.id) { index, pin in
                                    CaptureCard(pin: pin, groups: groups, staggerIndex: index,
                                                currentUserId: currentUserId) {
                                        onCaptureDeleted?(pin.id)
                                        dismiss()
                                    }
                                    .padding(.horizontal, 16)
                                    .tag(index)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .never))
                            .frame(minHeight: 260)

                            // Active page dots
                            HStack(spacing: 6) {
                                ForEach(0..<uniquePins.count, id: \.self) { index in
                                    Circle()
                                        .fill(index == currentPage ? Color.nommOrange : Color.secondary.opacity(0.3))
                                        .frame(width: index == currentPage ? 8 : 6,
                                               height: index == currentPage ? 8 : 6)
                                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentPage)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
        .task {
            if let placeId = annotation.googlePlaceId {
                await vm.load(googlePlaceId: placeId)
            } else if let venueId = annotation.venueId {
                await vm.loadFromDB(venueId: venueId)
            }
        }
    }

    // MARK: - Photo header

    @ViewBuilder
    private var photoHeader: some View {
        let resolvedUrl: URL? = {
            let s = vm.info?.photoUrl ?? annotation.displayPhotoUrl
            return s.flatMap { URL(string: $0) }
        }()

        CachedAsyncRect(url: resolvedUrl, height: 220) {
            ZStack {
                LinearGradient(
                    colors: [Color.nommOrange.opacity(0.15), Color(.systemGray6)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Text("\u{1F374}").font(.system(size: 52))
            }
        }
    }

    // MARK: - Helpers

    private func openInMaps() {
        nommHaptic(.light)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: annotation.coordinate))
        item.name = annotation.venueName
        item.openInMaps()
    }
}

// MARK: - Individual capture card

private struct CaptureCard: View {
    let pin: CapturePin
    let groups: [GroupDTO]
    var staggerIndex: Int = 0
    var currentUserId: UUID? = nil
    var onDelete: (() -> Void)? = nil

    @State private var appeared = false
    @State private var showDeleteConfirm = false

    private var sharedGroups: [GroupDTO] { groups.filter { pin.groupIds.contains($0.id) } }
    private var ringColor: Color? { sharedGroups.first.map { Color(hex: $0.colorHex) } }
    private var isOwnCapture: Bool { pin.userId == currentUserId }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // Capture photo (full width, rounded top)
            if let urlStr = pin.photoUrl, let url = URL(string: urlStr) {
                CachedAsyncRect(url: url, height: 160) {
                    EmptyView()
                }
            }

            VStack(alignment: .leading, spacing: 8) {

                // Header: avatar + username + timestamp + emoji
                HStack(spacing: 10) {
                    InitialsAvatarView(
                        username: pin.username,
                        diameter: 38,
                        ringColor: ringColor,
                        avatarUrl: pin.avatarUrl
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pin.username).font(.subheadline.weight(.bold))
                        Text(pin.visitedAt, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let emoji = pin.emojiRating {
                        Text(emoji)
                            .font(.title2)
                            .scaleEffect(appeared ? 1.0 : 0.8)
                    }
                }

                // Note
                if let note = pin.note, !note.isEmpty {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Group tag + delete button row
                HStack {
                    if let group = sharedGroups.first {
                        HStack(spacing: 4) {
                            Circle().fill(Color(hex: group.colorHex)).frame(width: 6, height: 6)
                            Text(group.name).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color(hex: group.colorHex).opacity(0.12), in: Capsule())
                    }

                    Spacer()

                    // Visible delete button for own captures
                    if isOwnCapture {
                        Button {
                            nommHaptic(.light)
                            showDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(6)
                                .background(Color(.tertiarySystemBackground), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 16)
        .confirmationDialog("Delete this capture?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { onDelete?() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .onAppear {
            let delay = Double(staggerIndex) * 0.08
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                    appeared = true
                }
            }
        }
    }
}
