import SwiftUI

// MARK: - Onboarding (first-launch carousel)

private struct OnboardingPageData {
    let sfSymbol: String
    let title: String
    let subtitle: String
}

struct OnboardingView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var currentPage = 0

    private let pages: [OnboardingPageData] = [
        .init(sfSymbol: "fork.knife",
              title: "connecting bite by bite",
              subtitle: "Your friends' favourite restaurants, all in one place."),
        .init(sfSymbol: "mappin.and.ellipse",
              title: "drop a pin every visit",
              subtitle: "Tap an emoji and capture any spot. Done in two taps."),
        .init(sfSymbol: "person.3.fill",
              title: "live feed from your crew",
              subtitle: "See every capture from your group the moment it happens."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Text("nomm.")
                .font(.system(size: 28, weight: .black, design: .rounded))
                .foregroundStyle(Color.nommOrange)
                .padding(.top, 60)
                .padding(.bottom, 8)

            TabView(selection: $currentPage) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                    OnboardingPageView(page: page)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 8) {
                ForEach(0..<pages.count, id: \.self) { index in
                    Capsule()
                        .fill(currentPage == index ? Color.nommOrange : Color(.systemGray4))
                        .frame(width: currentPage == index ? 20 : 8, height: 8)
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentPage)
                }
            }
            .padding(.vertical, 28)

            VStack(spacing: 16) {
                if let error = authViewModel.errorMessage {
                    Text(error)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 40)
                }
                if authViewModel.isLoading {
                    ProgressView().tint(Color.nommOrange).frame(height: 56)
                } else {
                    AppleSignInButton {
                        hasSeenOnboarding = true
                        Task { await authViewModel.signInWithApple() }
                    }
                    .frame(height: 56)
                    .padding(.horizontal, 40)
                }
            }
            .padding(.bottom, 60)
        }
    }
}

private struct OnboardingPageView: View {
    let page: OnboardingPageData
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.nommOrange.opacity(0.12))
                    .frame(width: 130, height: 130)
                Image(systemName: page.sfSymbol)
                    .font(.system(size: 52))
                    .foregroundStyle(Color.nommOrange)
            }
            .scaleEffect(appeared ? 1 : 0.7)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 10) {
                Text(page.title)
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Text(page.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 16)

            Spacer()
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.05)) {
                appeared = true
            }
        }
        .onDisappear { appeared = false }
    }
}
