import Foundation
import SwiftUI
import UIKit
import AuthenticationServices
import CryptoKit

// MARK: - Auth state

enum AuthState {
    case loading
    case signIn
    case needsUsername(suggested: String)
    case authenticated
}

// MARK: - ViewModel

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var authState: AuthState = .loading
    @Published var currentUser: UserProfile?
    @Published var isLoading = false
    @Published var errorMessage: String?

    // Convenience for legacy call sites
    var isAuthenticated: Bool {
        if case .authenticated = authState { return true }
        return false
    }

    private let client = SupabaseService.shared.client
    private var coordinator: AppleSignInCoordinator?

    init() {
        Task { await restoreSession() }
    }

    // MARK: - Session restore

    func restoreSession() async {
        guard let session = try? await client.auth.session else {
            authState = .signIn
            return
        }
        await loadUser(supabaseId: session.user.id)

        // Listen for auth state changes (handles session expiry mid-use)
        Task { [weak self] in
            for await (event, _) in self?.client.auth.authStateChanges ?? AsyncStream { $0.finish() } {
                guard let self else { break }
                if event == .signedOut {
                    await MainActor.run {
                        self.currentUser = nil
                        self.authState = .signIn
                    }
                }
            }
        }
    }

    // MARK: - Sign in with Apple

    func signInWithApple() async {
        isLoading = true
        errorMessage = nil

        let rawNonce = randomNonceString()
        let hashedNonce = sha256(rawNonce)

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = hashedNonce

        let localCoordinator = AppleSignInCoordinator()
        coordinator = localCoordinator

        do {
            let credential = try await withCheckedThrowingContinuation { continuation in
                localCoordinator.continuation = continuation
                let controller = ASAuthorizationController(authorizationRequests: [request])
                controller.delegate = localCoordinator
                controller.presentationContextProvider = localCoordinator
                localCoordinator.controller = controller   // retain the controller
                controller.performRequests()
            }

            coordinator = nil

            guard let tokenData = credential.identityToken,
                  let tokenString = String(data: tokenData, encoding: .utf8) else {
                throw AuthError.missingToken
            }

            // Apple only provides fullName on the very first authorization
            let suggested = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }
                .joined(separator: " ")

            let session = try await client.auth.signInWithIdToken(
                credentials: .init(provider: .apple, idToken: tokenString, nonce: rawNonce)
            )

            await loadUser(supabaseId: session.user.id, suggestedName: suggested.isEmpty ? nil : suggested)

        } catch let error as ASAuthorizationError where error.code == .canceled {
            coordinator = nil
            // User cancelled — don't show an error
        } catch {
            coordinator = nil
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: - Complete sign-up (new users choosing their username)

    func completeSignUp(username: String) async {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let session = try? await client.auth.session else { return }

        // Format validation
        if trimmed.count < 3 {
            errorMessage = "Username must be at least 3 characters"
            return
        }
        if trimmed.count > 20 {
            errorMessage = "Username must be 20 characters or fewer"
            return
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        if trimmed.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            errorMessage = "Letters, numbers, and underscores only"
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            // Uniqueness check
            struct IDOnly: Decodable { let id: UUID }
            let conflicts: [IDOnly] = try await client
                .from("users")
                .select("id")
                .eq("username", value: trimmed)
                .execute()
                .value
            guard conflicts.isEmpty else { throw UsernameError.taken }

            let userId = session.user.id
            try await client
                .from("users")
                .insert(["id": userId.uuidString, "username": trimmed])
                .execute()

            currentUser = UserProfile(id: userId, username: trimmed, avatarUrl: nil, createdAt: Date())
            authState = .authenticated
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: - Sign out

    func signOut() {
        Task {
            try? await client.auth.signOut()
            currentUser = nil
            authState = .signIn
        }
    }

    // MARK: - Update avatar

    func updateAvatar(_ image: UIImage) async throws {
        guard let user = currentUser else { return }
        let url = try await ImageUploadService.shared.uploadAvatar(image, userId: user.id)
        try await client
            .from("users")
            .update(["avatar_url": url])
            .eq("id", value: user.id)
            .execute()
        currentUser?.avatarUrl = url
    }

    // MARK: - Update username (settings)

    func updateUsername(_ newUsername: String) async throws {
        let trimmed = newUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let user = currentUser else { return }

        struct IDOnly: Decodable { let id: UUID }
        let conflicts: [IDOnly] = try await client
            .from("users")
            .select("id")
            .eq("username", value: trimmed)
            .neq("id", value: user.id)
            .limit(1)
            .execute()
            .value
        guard conflicts.isEmpty else { throw UsernameError.taken }

        try await client
            .from("users")
            .update(["username": trimmed])
            .eq("id", value: user.id)
            .execute()
        currentUser?.username = trimmed
    }

    // MARK: - Update emoji history

    /// Appends emoji to history (frequency order), updates cache and persists to Supabase.
    func updateEmojiHistory(_ emoji: String) {
        guard var user = currentUser else { return }
        var history = user.emojiHistory
        history.append(emoji)
        if history.count > 200 { history = Array(history.suffix(200)) }
        user.emojiHistory = history
        currentUser = user
        Task {
            try? await client
                .from("users")
                .update(["emoji_history": history])
                .eq("id", value: user.id)
                .execute()
        }
    }

    // MARK: - Internal helpers

    private func loadUser(supabaseId: UUID, suggestedName: String? = nil) async {
        do {
            let rows: [UserProfile] = try await client
                .from("users")
                .select("id, username, avatar_url, emoji_history, created_at")
                .eq("id", value: supabaseId.uuidString)
                .limit(1)
                .execute()
                .value

            if let profile = rows.first {
                currentUser = profile
                authState = .authenticated
            } else {
                authState = .needsUsername(suggested: suggestedName ?? "")
            }
        } catch {
            authState = .signIn
        }
    }

    private func randomNonceString(length: Int = 32) -> String {
        var randomBytes = [UInt8](repeating: 0, count: length)
        let errorCode = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        precondition(errorCode == errSecSuccess, "Unable to generate nonce")
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        return String(randomBytes.map { charset[Int($0) % charset.count] })
    }

    private func sha256(_ input: String) -> String {
        let hash = SHA256.hash(data: Data(input.utf8))
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Apple Sign In coordinator (handles ASAuthorizationController delegates)

private final class AppleSignInCoordinator: NSObject,
    ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding
{
    var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    // Strong reference so the controller isn't deallocated before the callback
    var controller: ASAuthorizationController?

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        self.controller = nil
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            continuation?.resume(throwing: AuthError.missingToken)
            continuation = nil
            return
        }
        continuation?.resume(returning: credential)
        continuation = nil
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        self.controller = nil
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow }) ?? UIWindow()
    }
}

// MARK: - Errors

enum AuthError: LocalizedError {
    case missingToken
    var errorDescription: String? { "Sign in failed — could not read Apple credential." }
}

enum UsernameError: LocalizedError {
    case taken
    var errorDescription: String? { "That username is already taken." }
}
