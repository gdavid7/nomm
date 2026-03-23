import SwiftUI
import AuthenticationServices

struct SignInView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel

    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: CGFloat = 0
    @State private var taglineOpacity: CGFloat = 0
    @State private var buttonOpacity: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 12) {
                Text("nomm.")
                    .font(.system(size: 56, weight: .black, design: .rounded))
                    .foregroundStyle(Color.nommOrange)
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)
                Text("see where your friends ate last night.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .opacity(taglineOpacity)
            }

            Spacer()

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
                    ProgressView()
                        .tint(Color.nommOrange)
                        .frame(height: 56)
                } else {
                    // App Store requires the exact Apple-styled button
                    AppleSignInButton {
                        Task { await authViewModel.signInWithApple() }
                    }
                    .frame(height: 56)
                    .padding(.horizontal, 40)
                    .opacity(buttonOpacity)
                }
            }
            .padding(.bottom, 60)
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                logoScale = 1.0
                logoOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.3)) {
                taglineOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.5)) {
                buttonOpacity = 1.0
            }
        }
    }
}

// MARK: - UIViewRepresentable wrapper for ASAuthorizationAppleIDButton

struct AppleSignInButton: UIViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: .white)
        button.cornerRadius = 14
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {}

    final class Coordinator: NSObject {
        let action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tapped() { action() }
    }
}
