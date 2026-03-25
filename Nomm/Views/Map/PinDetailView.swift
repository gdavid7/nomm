import SwiftUI
import MapKit

// MARK: - Unified venue detail sheet

struct VenueDetailSheet: View {
    let annotation: AnnotatedVenuePin
    let groups: [GroupDTO]
    let userLocation: CLLocationCoordinate2D?
    let onCaptureSelected: (VenueSelection) -> Void
    var currentUserId: UUID? = nil
    var onCaptureDeleted: ((UUID) -> Void)? = nil

    @StateObject private var vm = VenueDetailViewModel()
    @Environment(\.dismiss) private var dismiss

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

    private var groupCounts: [GroupCount] {
        var counts: [UUID: Int] = [:]
        for pin in uniquePins {
            for gid in pin.groupIds { counts[gid, default: 0] += 1 }
        }
        return groups
            .compactMap { g in counts[g.id].map { GroupCount(group: g, count: $0) } }
            .sorted { $0.count > $1.count }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                photoHeader

                // ── Venue header ──────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 8) {
                    Text(annotation.venueName)
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .foregroundStyle(.primary)

                    // Category label (e.g. "Restaurant", "Cafe", "Bar")
                    if let cat = vm.info?.category {
                        Text(cat)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.nommOrange)
                    }

                    if let addr = annotation.venueAddress ?? vm.info?.address {
                        Text(addr)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    // Status row: open/closed + price + distance
                    HStack(spacing: 10) {
                        if let statusText = openStatusText {
                            Text(statusText)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(vm.info?.isOpenNow == true ? .green : .red)
                        }
                        if let price = vm.info?.priceLevel, price > 0 {
                            Text(String(repeating: "$", count: price))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        if let dist = distanceToVenue {
                            Text(dist < 1000
                                 ? String(format: "%.0f m", dist)
                                 : String(format: "%.1f km", dist / 1000))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Group counts
                    if !uniquePins.isEmpty {
                        let counts = groupCounts
                        if counts.isEmpty {
                            Text("\(uniquePins.count) friend\(uniquePins.count == 1 ? "" : "s") captured this")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: 8) {
                                ForEach(counts) { entry in
                                    HStack(spacing: 4) {
                                        Circle().fill(Color(hex: entry.group.colorHex)).frame(width: 6, height: 6)
                                        Text("\(entry.count) from \(entry.group.name)")
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 14)

                // ── Quick actions (Apple Maps, phone, website) ────────────────
                quickActionsRow
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)

                Divider()

                // ── Hours (if available) ──────────────────────────────────────
                if let hours = vm.info?.weekdayDescriptions, !hours.isEmpty {
                    VenueHoursRow(hours: hours)
                    Divider()
                }

                // ── Captures list ─────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 12) {
                    if uniquePins.isEmpty {
                        // No captures — CTA
                        VStack(spacing: 16) {
                            Text("No captures yet")
                                .font(.subheadline.weight(.semibold))
                            Text("Be the first to capture this spot")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if isNearby {
                                Button {
                                    nommHaptic()
                                    onCaptureSelected(VenueSelection(
                                        name: annotation.venueName,
                                        coordinate: annotation.coordinate,
                                        applePlaceId: nil,
                                        address: annotation.venueAddress,
                                        existingVenueId: annotation.venueId
                                    ))
                                } label: {
                                    HStack(spacing: 6) {
                                        Text("Capture")
                                            .font(.system(size: 16, weight: .bold, design: .rounded))
                                        Text("\u{1F4CD}")
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(Color.nommOrange)
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .padding(.horizontal, 20)
                    } else {
                        // All captures in a flat list (no carousel)
                        Text("\(uniquePins.count) \(uniquePins.count == 1 ? "capture" : "captures")")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 20)
                            .padding(.top, 16)

                        ForEach(Array(uniquePins.enumerated()), id: \.element.id) { index, pin in
                            CaptureRow(pin: pin, groups: groups, currentUserId: currentUserId) {
                                onCaptureDeleted?(pin.id)
                                dismiss()
                            }
                            .padding(.horizontal, 16)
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
            if let venueId = annotation.venueId {
                await vm.load(
                    venueId: venueId,
                    coordinate: annotation.coordinate,
                    venueName: annotation.venueName
                )
            } else {
                // No Supabase record — fetch from MapKit only
                await vm.loadFromMapKit(
                    name: annotation.venueName,
                    coordinate: annotation.coordinate
                )
            }
        }
    }

    // MARK: - Open status with closing time

    private var openStatusText: String? {
        guard let isOpen = vm.info?.isOpenNow else { return nil }
        if isOpen {
            if let closingTime = todayClosingTime {
                return "Open \u{00B7} closes \(closingTime)"
            }
            return "Open now"
        } else {
            return "Closed"
        }
    }

    /// Parse today's closing time from weekday_descriptions like "Monday: 9:00 AM – 10:00 PM"
    private var todayClosingTime: String? {
        guard let hours = vm.info?.weekdayDescriptions, !hours.isEmpty else { return nil }
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: Date()) // 1=Sun, 2=Mon...
        // weekday_descriptions is typically 0=Mon...6=Sun
        let index = (weekday + 5) % 7  // convert to 0=Mon index
        guard index < hours.count else { return nil }
        let todayHours = hours[index]
        // Parse closing time from format like "Monday: 9:00 AM – 10:00 PM"
        if let dashRange = todayHours.range(of: " – ") ?? todayHours.range(of: "–") ?? todayHours.range(of: "-") {
            let closing = String(todayHours[dashRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !closing.lowercased().contains("closed") {
                return closing
            }
        }
        return nil
    }

    // MARK: - Quick actions row

    private var quickActionsRow: some View {
        HStack(spacing: 10) {
            // Open in Apple Maps
            ActionButton(icon: "map.fill", label: "Maps") {
                openInMaps()
            }

            // Phone
            if let phone = vm.info?.phone {
                ActionButton(icon: "phone.fill", label: "Call") {
                    if let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                        UIApplication.shared.open(url)
                    }
                }
            }

            // Website
            if let website = vm.info?.website {
                ActionButton(icon: "safari.fill", label: "Website") {
                    if let url = URL(string: website.hasPrefix("http") ? website : "https://\(website)") {
                        UIApplication.shared.open(url)
                    }
                }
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

        CachedAsyncRect(url: resolvedUrl, height: 200) {
            ZStack {
                LinearGradient(
                    colors: [Color.nommOrange.opacity(0.15), Color(.systemGray6)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Text(annotation.displayEmoji).font(.system(size: 52))
            }
        }
    }

    private func openInMaps() {
        nommHaptic(.light)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: annotation.coordinate))
        item.name = annotation.venueName
        item.openInMaps()
    }
}

// MARK: - Action button (Maps, Call, Website)

private struct ActionButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            nommHaptic(.light)
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.nommOrange)
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Compact capture row (replaces carousel cards)

private struct CaptureRow: View {
    let pin: CapturePin
    let groups: [GroupDTO]
    var currentUserId: UUID? = nil
    var onDelete: (() -> Void)? = nil

    @State private var showDeleteConfirm = false

    private var sharedGroups: [GroupDTO] { groups.filter { pin.groupIds.contains($0.id) } }
    private var ringColor: Color? { sharedGroups.first.map { Color(hex: $0.colorHex) } }
    private var isOwnCapture: Bool { pin.userId == currentUserId }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Photo (if exists)
            if let urlStr = pin.photoUrl, let url = URL(string: urlStr) {
                CachedAsyncRect(url: url, height: 140) { EmptyView() }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            HStack(spacing: 10) {
                InitialsAvatarView(
                    username: pin.username,
                    diameter: 34,
                    ringColor: ringColor,
                    avatarUrl: pin.avatarUrl
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(pin.username)
                        .font(.subheadline.weight(.bold))
                    Text(nommRelativeTimestamp(pin.visitedAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let rating = pin.emojiRating {
                    BitesDisplay(rating: rating, size: 9)
                }

                if isOwnCapture {
                    Button {
                        nommHaptic(.light)
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(5)
                            .background(Color(.tertiarySystemBackground), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, pin.photoUrl != nil ? 10 : 0)

            // Note
            if let note = pin.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }

            // Group pills
            if !sharedGroups.isEmpty {
                HStack(spacing: 4) {
                    ForEach(sharedGroups) { group in
                        HStack(spacing: 3) {
                            Circle().fill(Color(hex: group.colorHex)).frame(width: 5, height: 5)
                            Text(group.name).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(hex: group.colorHex).opacity(0.12), in: Capsule())
                    }
                }
                .padding(.top, 6)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .confirmationDialog("Delete this capture?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { onDelete?() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }
}

// MARK: - Venue hours (expandable)

private struct VenueHoursRow: View {
    let hours: [String]
    @State private var isExpanded = false

    var body: some View {
        Button {
            nommHaptic(.light)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                isExpanded.toggle()
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(Color.nommOrange)
                        .frame(width: 24)
                    Text("Hours")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                if isExpanded {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(hours, id: \.self) { line in
                            Text(line)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 54)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Group count helper

private struct GroupCount: Identifiable {
    let group: GroupDTO
    let count: Int
    var id: UUID { group.id }
}
