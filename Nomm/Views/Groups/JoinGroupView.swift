import SwiftUI

struct JoinGroupView: View {
    let onJoin: (String) async throws -> Void
    var prefillCode: String = ""

    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var isJoining = false
    @State private var showError = false
    @State private var errorMessage = ""

    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground).ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer().frame(height: 32)

                    // Hero
                    VStack(spacing: 12) {
                        Text("\u{1F91D}")
                            .font(.system(size: 64))

                        Text("Join your friends")
                            .font(.system(size: 26, weight: .black, design: .rounded))

                        Text("Paste the invite code and you're in.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }

                    Spacer().frame(height: 36)

                    // Card
                    VStack(spacing: 16) {
                        Text("INVITE CODE")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .tracking(1.2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        TextField("NOMM-XXXXXX", text: $code)
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.characters)
                            .focused($fieldFocused)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(Color(.tertiarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(20)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 20)

                    Spacer().frame(height: 12)

                    Text("Ask a friend to share their group invite code.")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 40)
                        .multilineTextAlignment(.center)

                    Spacer()

                    // Join button
                    Button {
                        nommHaptic()
                        join()
                    } label: {
                        Group {
                            if isJoining {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text("Join group")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .foregroundStyle(.white)
                        .background(
                            code.trimmingCharacters(in: .whitespaces).isEmpty || isJoining
                                ? Color.gray.opacity(0.4)
                                : Color.nommOrange
                        )
                        .clipShape(Capsule())
                        .shadow(
                            color: code.trimmingCharacters(in: .whitespaces).isEmpty || isJoining
                                ? .clear
                                : Color.nommOrange.opacity(0.4),
                            radius: 10, x: 0, y: 4
                        )
                    }
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || isJoining)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Join a group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isJoining)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Join") { join() }
                        .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || isJoining)
                }
            }
            .alert("Couldn't join group", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage)
            }
            .onAppear {
                if !prefillCode.isEmpty { code = prefillCode }
                fieldFocused = true
            }
        }
    }

    private func join() {
        isJoining = true
        Task {
            do {
                try await onJoin(code)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
            isJoining = false
        }
    }
}
