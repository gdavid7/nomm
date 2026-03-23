import SwiftUI

struct UsernameSetupView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    var suggestedName: String = ""

    @State private var username = ""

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

    private var canSubmit: Bool {
        let t = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && validationError == nil && !authViewModel.isLoading
    }

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Text("nomm.")
                .font(.system(size: 56, weight: .black, design: .rounded))
                .foregroundStyle(Color.nommOrange)

            Text("what do your friends call you?")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                TextField("username", text: $username)
                    .font(.system(size: 18, weight: .medium, design: .rounded))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(
                                validationError != nil ? Color.red.opacity(0.5) :
                                    username.isEmpty ? Color.clear : Color.nommOrange.opacity(0.4),
                                lineWidth: 1.5
                            )
                    )
                    .onChange(of: username) { _, new in
                        if new.count > 20 { username = String(new.prefix(20)) }
                    }

                if let error = validationError ?? authViewModel.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 40)

            Button {
                Task {
                    await authViewModel.completeSignUp(username: username)
                }
            } label: {
                Group {
                    if authViewModel.isLoading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Let's go")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(canSubmit ? Color.nommOrange : Color.nommOrange.opacity(0.4))
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .shadow(color: canSubmit ? Color.nommOrange.opacity(0.4) : .clear, radius: 10, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 40)
            .disabled(!canSubmit)

            Spacer()
        }
        .onAppear {
            username = suggestedName
        }
    }
}
