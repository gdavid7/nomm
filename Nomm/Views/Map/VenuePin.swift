import SwiftUI
import MapKit

// MARK: - Unified pin data model (both states share this)

struct AnnotatedVenuePin: Identifiable, Equatable {
    let id: String                        // stable string key for dedup
    let coordinate: CLLocationCoordinate2D
    let venueName: String
    let venueAddress: String?
    let googlePlaceId: String?            // nil for orphaned captures without Google data
    let pins: [CapturePin]               // empty = uncaptured; newest first
    var photoUrl: String?                 // resolved photo URL (Supabase CDN)
    let rating: Double?
    let priceLevel: Int?

    var isCaptured: Bool { !pins.isEmpty }
    var venueId: UUID? { pins.first?.venueId }

    /// Priority: capture photo → venue photo → spot photo
    var displayPhotoUrl: String? {
        pins.first(where: { $0.photoUrl != nil })?.photoUrl
            ?? pins.first?.venuePhotoUrl
            ?? photoUrl
    }

    static func == (lhs: AnnotatedVenuePin, rhs: AnnotatedVenuePin) -> Bool {
        lhs.id == rhs.id
            && lhs.venueName == rhs.venueName
            && lhs.photoUrl == rhs.photoUrl
            && lhs.pins.map { $0.id } == rhs.pins.map { $0.id }
    }
}

// MARK: - The pin component (renders both states)

struct VenuePin: View {
    let annotation: AnnotatedVenuePin
    let groups: [GroupDTO]
    var staggerIndex: Int = 0
    let onTap: () -> Void

    @State private var pinScale: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: -16) {
                VenueCircle(photoUrl: annotation.displayPhotoUrl)
                if annotation.isCaptured {
                    AvatarStack(pins: annotation.pins, groups: groups)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(.black.opacity(0.68), in: Capsule())
            .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 3)
            .contentShape(Capsule())
            .onTapGesture { nommHaptic(.light); onTap() }
            .contextMenu {
                Button {
                    nommHaptic(.light)
                    onTap()
                } label: {
                    Label("View details", systemImage: "info.circle")
                }
                if annotation.isCaptured {
                    Label("\(annotation.pins.count) \(annotation.pins.count == 1 ? "capture" : "captures")", systemImage: "camera.fill")
                }
            } preview: {
                VStack(alignment: .leading, spacing: 8) {
                    if let urlStr = annotation.displayPhotoUrl, let url = URL(string: urlStr) {
                        CachedAsyncRect(url: url, height: 140) {
                            Color(.systemGray5).frame(height: 140)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(annotation.venueName)
                            .font(.headline.weight(.bold))
                        if annotation.isCaptured {
                            Text("\(annotation.pins.count) friend\(annotation.pins.count == 1 ? "" : "s") captured this")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
                .frame(width: 240)
            }

            Text(annotation.venueName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: 140)
                .truncationMode(.tail)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.62), in: Capsule())
                .allowsHitTesting(false)
        }
        .scaleEffect(pinScale)
        .onAppear {
            let delay = Double(min(staggerIndex, 20)) * 0.05 // 50ms stagger, cap at 1s
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    pinScale = 1.0
                }
            }
        }
    }
}

// MARK: - Venue circle (48pt, orange ring, cached image or emoji fallback)

private struct VenueCircle: View {
    let photoUrl: String?
    private let diameter: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().fill(Color(.systemGray5))
            if let urlStr = photoUrl, let url = URL(string: urlStr) {
                CachedAsyncImage(url: url, diameter: diameter) {
                    Text("\u{1F374}").font(.system(size: 20))
                }
            } else {
                // No photo URL at all — show emoji immediately, no shimmer
                Text("\u{1F374}").font(.system(size: 20))
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.nommOrange, lineWidth: 2.5))
        .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Avatar stack (captured pins only)

private struct AvatarStack: View {
    let pins: [CapturePin]
    let groups: [GroupDTO]

    private var displayItems: [StackItem] {
        if pins.count <= 3 { return pins.map { .avatar($0) } }
        return [.avatar(pins[0]), .avatar(pins[1]), .avatar(pins[2]), .overflow(pins.count - 3)]
    }

    enum StackItem { case avatar(CapturePin); case overflow(Int) }

    var body: some View {
        HStack(spacing: -13) { // 35% overlap of 38pt avatars
            ForEach(Array(displayItems.enumerated()), id: \.offset) { index, item in
                switch item {
                case .avatar(let pin):
                    avatarView(pin: pin).zIndex(Double(index))
                case .overflow(let n):
                    overflowView(n: n).zIndex(Double(index))
                }
            }
        }
    }

    @ViewBuilder
    private func avatarView(pin: CapturePin) -> some View {
        let ringColor = groupRingColor(for: pin)
        ZStack {
            Circle().fill(ringColor).frame(width: 42, height: 42) // 38pt avatar + 2pt ring
            if let urlString = pin.avatarUrl, let url = URL(string: urlString) {
                CachedAsyncImage(url: url, diameter: 38) {
                    initialsCircle(username: pin.username, diameter: 38)
                }
            } else {
                initialsCircle(username: pin.username, diameter: 38)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
    }

    private func initialsCircle(username: String, diameter: CGFloat) -> some View {
        ZStack {
            Circle().fill(AvatarHelpers.color(for: username))
            Text(AvatarHelpers.initials(from: username))
                .font(.system(size: diameter * 0.34, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
    }

    private func overflowView(n: Int) -> some View {
        ZStack {
            Circle().fill(Color(.darkGray))
            Text("+\(n)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white)
        }
        .frame(width: 38, height: 38)
        .clipShape(Circle())
        .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
    }

    private func groupRingColor(for pin: CapturePin) -> Color {
        guard let gid = pin.groupIds.first,
              let group = groups.first(where: { $0.id == gid }) else { return .nommOrange }
        return Color(hex: group.colorHex)
    }
}
