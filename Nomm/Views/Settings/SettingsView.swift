import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var isSaving = false
    @State private var showError = false
    @State private var errorMessage = ""

    // Avatar upload states
    @State private var showImagePicker = false
    @State private var pendingAvatar: UIImage? = nil
    @State private var isUploadingAvatar = false
    @State private var showModerationError = false

    // MARK: - Username validation (mirrors UsernameSetupView)

    private var validationError: String? {
        let t = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if t.count < 3 { return "Must be at least 3 characters" }
        if t.count > 20 { return "Must be 20 characters or fewer" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        if t.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Letters, numbers, and underscores only"
        }
        return nil
    }

    private var saveDisabled: Bool {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            || trimmed == authViewModel.currentUser?.username
            || validationError != nil
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    avatarSection
                    usernameSection
                    aboutSection
                    signOutButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(saveDisabled || isSaving)
                        .tint(Color.nommOrange)
                }
            }
            .alert("Couldn't save", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage)
            }
            .alert("Photo rejected", isPresented: $showModerationError) {
                Button("OK") {}
            } message: {
                Text("This photo doesn't look quite right.")
            }
            .sheet(isPresented: $showImagePicker) {
                ImagePicker { image in
                    pendingAvatar = image
                }
            }
            .onChange(of: pendingAvatar) { _, photo in
                guard let photo else { return }
                isUploadingAvatar = true
                Task {
                    let ok = await ImageUploadService.shared.isAcceptable(photo)
                    if ok {
                        do {
                            try await authViewModel.updateAvatar(photo)
                        } catch {
                            errorMessage = error.localizedDescription
                            showError = true
                        }
                    } else {
                        showModerationError = true
                    }
                    pendingAvatar = nil
                    isUploadingAvatar = false
                }
            }
        }
        .onAppear {
            username = authViewModel.currentUser?.username ?? ""
        }
    }

    // MARK: - Avatar Section

    private var avatarSection: some View {
        VStack(spacing: 12) {
            Button {
                nommHaptic(.light)
                showImagePicker = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    if isUploadingAvatar {
                        Circle()
                            .fill(Color(.systemGray5))
                            .frame(width: 100, height: 100)
                            .overlay(ProgressView())
                    } else {
                        InitialsAvatarView(
                            username: authViewModel.currentUser?.username ?? "",
                            diameter: 100,
                            avatarUrl: authViewModel.currentUser?.avatarUrl
                        )
                    }

                    Image(systemName: "camera.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Color.nommOrange, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)
                        .offset(x: 4, y: 4)
                }
            }
            .buttonStyle(.plain)
            .disabled(isUploadingAvatar)

            Text("Tap to change photo")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    // MARK: - Username Section

    private var usernameSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Username")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.leading, 4)

            TextField("username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onChange(of: username) { _, new in
                    if new.count > 20 { username = String(new.prefix(20)) }
                }

            if let error = validationError {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                    Text(error)
                        .font(.caption)
                }
                .foregroundStyle(.red)
                .padding(.leading, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: validationError)
    }

    // MARK: - About Section

    private var aboutSection: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Version")
                    .foregroundStyle(.primary)
                Spacer()
                Text("Nomm v1.0")
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()
                .padding(.leading, 16)

            Button {
                nommHaptic(.light)
                shareApp()
            } label: {
                HStack {
                    Text("Share Nomm")
                        .foregroundStyle(Color.nommOrange)
                    Spacer()
                    Image(systemName: "square.and.arrow.up")
                        .font(.body)
                        .foregroundStyle(Color.nommOrange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Sign Out

    private var signOutButton: some View {
        Button {
            nommHaptic(.medium)
            authViewModel.signOut()
            dismiss()
        } label: {
            Text("Sign out")
                .font(.body.weight(.semibold))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    // MARK: - Actions

    private func save() {
        isSaving = true
        Task {
            do {
                try await authViewModel.updateUsername(username)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
            isSaving = false
        }
    }

    private func shareApp() {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first,
              let rootVC = windowScene.windows.first?.rootViewController else { return }

        let items: [Any] = [
            "Check out Nomm - see where your friends eat!",
            URL(string: "https://apps.apple.com/app/nomm")!
        ]
        let ac = UIActivityViewController(activityItems: items, applicationActivities: nil)
        rootVC.present(ac, animated: true)
    }
}
