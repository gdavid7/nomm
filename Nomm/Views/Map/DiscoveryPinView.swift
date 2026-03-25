import SwiftUI

/// A subtle map pin for venues popular on Nomm but not yet from the user's friends.
/// Visually distinct from friend pins: smaller, warmer, no avatars.
struct DiscoveryPinView: View {
    let pin: DiscoveryPin
    let onTap: () -> Void

    @State private var pinScale: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .fill(Color.nommOrange.opacity(0.15))
                    .frame(width: 38, height: 38)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.nommOrange.opacity(0.5), lineWidth: 1.5)
                    )

                Text("\u{1F374}")
                    .font(.system(size: 16))
            }
            .shadow(color: Color.nommOrange.opacity(0.15), radius: 4, x: 0, y: 2)

            // Venue name + capture count
            VStack(spacing: 1) {
                Text(pin.venueName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: 100)
                    .truncationMode(.tail)

                HStack(spacing: 2) {
                    Text("\(pin.captureCount)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                    Image(systemName: "person.fill")
                        .font(.system(size: 7))
                }
                .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
        }
        .scaleEffect(pinScale)
        .accessibilityLabel("\(pin.venueName), \(pin.captureCount) captures")
        .accessibilityAddTraits(.isButton)
        .onTapGesture { onTap() }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.1)) {
                pinScale = 1.0
            }
        }
    }
}
