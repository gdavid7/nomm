import SwiftUI
import MapKit

// MARK: - Unified pin data model

struct AnnotatedVenuePin: Identifiable, Equatable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let venueName: String
    let venueAddress: String?
    let pins: [CapturePin]
    var photoUrl: String? = nil
    var categoryLabel: String? = nil  // "Cafe", "Bar", etc. — from MapKit

    var isCaptured: Bool { !pins.isEmpty }
    var venueId: UUID? { pins.first?.venueId }

    /// Priority: capture photo → venue photo
    var displayPhotoUrl: String? {
        pins.first(where: { $0.photoUrl != nil })?.photoUrl ?? photoUrl
    }

    /// Category-aware emoji: cafe=☕, bar=🍸, bakery=🧁, etc.
    /// Falls back to capture's emoji rating if it's a non-numeric emoji.
    var displayEmoji: String {
        if let rating = pins.first?.emojiRating, Int(rating) == nil {
            return rating  // user picked a custom emoji
        }
        return VenueEmoji.emoji(forLabel: categoryLabel)
    }

    static func == (lhs: AnnotatedVenuePin, rhs: AnnotatedVenuePin) -> Bool {
        lhs.id == rhs.id
            && lhs.venueName == rhs.venueName
            && lhs.photoUrl == rhs.photoUrl
            && lhs.pins.map { $0.id } == rhs.pins.map { $0.id }
    }
}

// MARK: - The pin component

struct VenuePin: View {
    let annotation: AnnotatedVenuePin
    let groups: [GroupDTO]
    var staggerIndex: Int = 0
    let onTap: () -> Void

    @State private var pinScale: CGFloat = 0.5
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: CGFloat = 0.7

    /// Most recent capture within 24 hours
    private var isFresh: Bool {
        annotation.pins.first.map { Date().timeIntervalSince($0.visitedAt) < 86_400 } ?? false
    }

    /// Most recent capture within 1 hour
    private var isHot: Bool {
        annotation.pins.first.map { Date().timeIntervalSince($0.visitedAt) < 3_600 } ?? false
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                // Pulse ring for fresh pins
                if isFresh {
                    Circle()
                        .strokeBorder(isHot ? Color.nommOrange : Color.nommOrange.opacity(0.5),
                                      lineWidth: isHot ? 2.5 : 1.5)
                        .frame(width: 68, height: 68)
                        .scaleEffect(pulseScale)
                        .opacity(pulseOpacity)
                        .onAppear {
                            withAnimation(
                                .easeOut(duration: 1.4).repeatForever(autoreverses: false)
                            ) {
                                pulseScale = 1.55
                                pulseOpacity = 0
                            }
                        }
                }

                HStack(spacing: -16) {
                    VenueCircle(
                        photoUrl: annotation.displayPhotoUrl,
                        emoji: annotation.displayEmoji,
                        isHot: isHot
                    )
                    if annotation.isCaptured {
                        AvatarStack(pins: annotation.pins, groups: groups)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(.black.opacity(0.68), in: Capsule())
                .shadow(color: isHot ? Color.nommOrange.opacity(0.4) : .black.opacity(0.45),
                        radius: isHot ? 10 : 6, x: 0, y: 3)
            }
            .contentShape(Capsule())
            .accessibilityLabel("\(annotation.venueName), \(annotation.pins.count) captures")
            .accessibilityAddTraits(.isButton)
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
            let delay = Double(min(staggerIndex, 20)) * 0.05
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    pinScale = 1.0
                }
            }
        }
    }
}

// MARK: - Venue circle (48pt, orange ring, photo or emoji)

private struct VenueCircle: View {
    let photoUrl: String?
    let emoji: String
    var isHot: Bool = false
    private let diameter: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().fill(Color(.systemGray5))
            if let urlStr = photoUrl, let url = URL(string: urlStr) {
                CachedAsyncImage(url: url, diameter: diameter) {
                    Text(emoji).font(.system(size: 22))
                }
            } else {
                Text(emoji).font(.system(size: 22))
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(
            isHot ? Color.nommOrange : Color.nommOrange.opacity(0.7),
            lineWidth: isHot ? 3.5 : 2.5
        ))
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
        HStack(spacing: -13) {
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
            Circle().fill(ringColor).frame(width: 42, height: 42)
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
