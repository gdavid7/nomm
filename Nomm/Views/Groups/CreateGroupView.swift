import SwiftUI

private let colorPalette = [
    "FF6B35", "E53935", "D81B60", "8E24AA",
    "1E88E5", "00897B", "43A047", "F4C430",
    "546E7A", "1A1A1A",
]

struct CreateGroupView: View {
    let onCreate: (String, String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selectedHex = "FF6B35"
    @State private var isCreating = false
    @State private var showError = false
    @State private var errorMessage = ""

    @FocusState private var nameFieldFocused: Bool

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    private var previewLetter: String {
        if let first = trimmedName.first {
            return String(first).uppercased()
        }
        return "?"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 28) {

                        // MARK: - Live preview circle

                        VStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: selectedHex))
                                    .frame(width: 96, height: 96)
                                    .shadow(
                                        color: Color(hex: selectedHex).opacity(0.45),
                                        radius: 16, x: 0, y: 8
                                    )

                                Text(previewLetter)
                                    .font(.system(size: 40, weight: .black, design: .rounded))
                                    .foregroundStyle(.white)
                                    .contentTransition(.numericText())
                                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: previewLetter)
                            }
                            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: selectedHex)

                            Text(trimmedName.isEmpty ? "your crew" : trimmedName)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(trimmedName.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                                .animation(.easeOut(duration: 0.15), value: trimmedName)
                        }
                        .padding(.top, 24)

                        // MARK: - Name input card

                        VStack(alignment: .leading, spacing: 10) {
                            Text("NAME YOUR CREW")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)

                            TextField("e.g. Foodie Crew", text: $name)
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .background(Color(.tertiarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(
                                            nameFieldFocused ? Color.nommOrange.opacity(0.6) : Color.clear,
                                            lineWidth: 2
                                        )
                                )
                                .focused($nameFieldFocused)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.words)
                                .submitLabel(.done)
                        }
                        .padding(.horizontal, 20)

                        // MARK: - Color picker card

                        VStack(alignment: .leading, spacing: 14) {
                            Text("PICK A VIBE")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)

                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5),
                                spacing: 12
                            ) {
                                ForEach(colorPalette, id: \.self) { hex in
                                    Button {
                                        nommHaptic(.light)
                                        selectedHex = hex
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 48, height: 48)
                                            .overlay {
                                                if selectedHex == hex {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 16, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .transition(.scale.combined(with: .opacity))
                                                }
                                            }
                                            .scaleEffect(selectedHex == hex ? 1.12 : 1.0)
                                            .animation(
                                                .spring(response: 0.3, dampingFraction: 0.6),
                                                value: selectedHex
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(16)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .padding(.horizontal, 20)

                        // MARK: - Create button

                        Button {
                            nommHaptic()
                            create()
                        } label: {
                            HStack(spacing: 8) {
                                if isCreating {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Text("Start this crew")
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                }
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                trimmedName.isEmpty || isCreating
                                    ? Color.gray.opacity(0.4)
                                    : Color.nommOrange
                            )
                            .clipShape(Capsule())
                            .shadow(
                                color: trimmedName.isEmpty
                                    ? .clear
                                    : Color.nommOrange.opacity(0.4),
                                radius: 10, x: 0, y: 4
                            )
                        }
                        .disabled(trimmedName.isEmpty || isCreating)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)

                        Spacer(minLength: 40)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Start a crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        nommHaptic()
                        create()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.nommOrange)
                    .disabled(trimmedName.isEmpty || isCreating)
                }
            }
            .alert("Couldn't create group", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage)
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    nameFieldFocused = true
                }
            }
        }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        isCreating = true
        Task {
            do {
                try await onCreate(trimmed, selectedHex)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
            isCreating = false
        }
    }
}
