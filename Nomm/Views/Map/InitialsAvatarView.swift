import SwiftUI

// MARK: - Shared avatar helpers (used by InitialsAvatarView and VenuePin's AvatarStack)

enum AvatarHelpers {
    static let palette: [Color] = [
        Color(red: 1.00, green: 0.42, blue: 0.21), // coral
        Color(red: 0.91, green: 0.30, blue: 0.52), // rose
        Color(red: 0.58, green: 0.35, blue: 0.90), // violet
        Color(red: 0.20, green: 0.53, blue: 0.95), // blue
        Color(red: 0.13, green: 0.69, blue: 0.55), // teal
        Color(red: 0.25, green: 0.78, blue: 0.35), // green
        Color(red: 0.95, green: 0.62, blue: 0.10), // amber
        Color(red: 0.85, green: 0.27, blue: 0.27), // red
    ]

    /// Deterministic hash stable across app launches (djb2 algorithm).
    static func stableHash(_ string: String) -> Int {
        var hash = 5381
        for char in string.utf8 {
            hash = ((hash &<< 5) &+ hash) &+ Int(char)
        }
        return abs(hash)
    }

    static func color(for username: String) -> Color {
        palette[stableHash(username) % palette.count]
    }

    static func initials(from username: String) -> String {
        let parts = username.split(separator: " ")
        if parts.count >= 2 {
            return (String(parts[0].prefix(1)) + String(parts[1].prefix(1))).uppercased()
        }
        return String(username.prefix(2)).uppercased()
    }
}

// MARK: - InitialsAvatarView

/// Circular avatar. Shows a cached remote photo when `avatarUrl` is supplied;
/// otherwise falls back to initials on a deterministic background color.
/// Pass `ringColor` to render a colored ring around the avatar.
struct InitialsAvatarView: View {
    let username: String
    var diameter: CGFloat = 44
    var ringColor: Color? = nil
    var avatarUrl: String? = nil

    var body: some View {
        ZStack {
            // Colored ring
            if let ring = ringColor {
                Circle()
                    .fill(ring)
                    .frame(width: diameter + 8, height: diameter + 8)
            }
            if ringColor != nil {
                Circle()
                    .fill(Color(.systemBackground).opacity(0.3))
                    .frame(width: diameter + 4, height: diameter + 4)
            }

            // Avatar content
            if let urlString = avatarUrl, let url = URL(string: urlString) {
                CachedAsyncImage(url: url, diameter: diameter) {
                    initialsCircle
                }
            } else {
                initialsCircle
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 5, x: 0, y: 2)
    }

    private var initialsCircle: some View {
        ZStack {
            Circle()
                .fill(AvatarHelpers.color(for: username))
                .frame(width: diameter, height: diameter)
            Text(AvatarHelpers.initials(from: username))
                .font(.system(size: diameter * 0.35, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }
}
