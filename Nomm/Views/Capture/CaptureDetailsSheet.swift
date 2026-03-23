import SwiftUI

private let noteLimit    = 40
private let defaultEmojis = ["🔥", "😋", "💀", "🤑"]

struct CaptureDetailsSheet: View {
    let selection: VenueSelection
    let userId: UUID
    let username: String
    let avatarUrl: String?
    let groups: [GroupDTO]
    let onCapture: (CapturePin) -> Void

    @StateObject private var viewModel = CaptureViewModel()
    @EnvironmentObject private var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedEmoji: String? = nil
    @State private var emojiScales: [String: CGFloat] = [:]
    @State private var note = ""
    @State private var isExpanded = false
    @State private var detent: PresentationDetent = .medium
    @State private var showError = false
    @State private var showEmojiKeyboard = false
    // Computed once on appear — prevents re-sorting on every keystroke
    @State private var pickerEmojis: [String] = defaultEmojis
    // Photo states
    @State private var selectedPhoto: UIImage? = nil
    @State private var showImagePicker = false
    @State private var pendingPhoto: UIImage? = nil
    @State private var showModerationError = false

    // Non-nil when the selected emoji came from the keyboard (not in the row)
    private var customSelectedEmoji: String? {
        guard let e = selectedEmoji, !pickerEmojis.contains(e) else { return nil }
        return e
    }

    private func buildPickerEmojis() -> [String] {
        let history = authViewModel.currentUser?.emojiHistory ?? []
        var freq: [String: Int] = [:]
        for e in history { freq[e, default: 0] += 1 }
        let sorted = freq.sorted { l, r in
            l.value != r.value ? l.value > r.value : l.key < r.key
        }.map(\.key)
        var result = Array(sorted.prefix(4))
        for d in defaultEmojis where result.count < 4 && !result.contains(d) {
            result.append(d)
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Venue name
                Text(selection.displayName)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(.top, 32)
                    .padding(.horizontal, 24)

                Text("How was it?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                    .padding(.bottom, 28)

                // ── Emoji picker ─────────────────────────────────────────────
                HStack(spacing: 8) {
                    ForEach(pickerEmojis, id: \.self) { emoji in
                        Button {
                            let wasSelected = selectedEmoji == emoji
                            selectedEmoji = wasSelected ? nil : emoji
                            nommHaptic(.light)
                            if !wasSelected { bounceEmoji(emoji) }
                        } label: {
                            Text(emoji)
                                .font(.system(size: 32))
                                .scaleEffect(emojiScales[emoji] ?? 1.0)
                                .frame(width: 52, height: 52)
                                .background(
                                    selectedEmoji == emoji
                                        ? Color.nommOrange.opacity(0.18)
                                        : Color(.tertiarySystemBackground)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .overlay {
                                    if selectedEmoji == emoji {
                                        RoundedRectangle(cornerRadius: 14)
                                            .strokeBorder(Color.nommOrange, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }

                    // + button — shows selected custom emoji if one is active
                    Button {
                        if customSelectedEmoji != nil {
                            selectedEmoji = nil
                        } else {
                            nommHaptic(.light)
                            detent = .large
                            // Small delay lets the sheet expand before the keyboard requests focus
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                showEmojiKeyboard = true
                            }
                        }
                    } label: {
                        Group {
                            if let emoji = customSelectedEmoji {
                                Text(emoji)
                                    .font(.system(size: 32))
                                    .scaleEffect(emojiScales[emoji] ?? 1.0)
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 52, height: 52)
                        .background(
                            customSelectedEmoji != nil
                                ? Color.nommOrange.opacity(0.18)
                                : Color(.tertiarySystemBackground)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            if customSelectedEmoji != nil {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(Color.nommOrange, lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 28)

                // ── Expanded content (note + photo) ────────────────────────
                if isExpanded {
                    VStack(alignment: .leading, spacing: 20) {
                        // Note field
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topLeading) {
                                if note.isEmpty {
                                    Text("Say something…")
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 8)
                                }
                                TextEditor(text: $note)
                                    .frame(minHeight: 72)
                                    .scrollContentBackground(.hidden)
                            }
                            .padding(12)
                            .background(Color(.tertiarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))

                            Text("\(noteLimit - note.count) left")
                                .font(.caption2)
                                .foregroundStyle(note.count > noteLimit - 5 ? Color.nommOrange : Color.secondary)
                        }

                        // Photo picker
                        photoSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // ── Hint when no emoji selected ───────────────────────────
                if selectedEmoji == nil && !viewModel.isSubmitting {
                    Text("Pick an emoji to capture")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.nommOrange.opacity(0.7))
                        .padding(.bottom, 4)
                }

                // ── Capture button ─────────────────────────────────────────
                Button {
                    nommHaptic()
                    capture()
                } label: {
                    Group {
                        if viewModel.isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Text("Capture")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(selectedEmoji != nil ? Color.nommOrange : Color.nommOrange.opacity(0.35))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .shadow(color: selectedEmoji != nil ? Color.nommOrange.opacity(0.4) : .clear, radius: 10, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isSubmitting || selectedEmoji == nil)
                .padding(.horizontal, 20)
                .padding(.bottom, 14)

                // Photo + note quick actions (more prominent than hidden toggle)
                if !isExpanded {
                    HStack(spacing: 12) {
                        Button {
                            nommHaptic(.light)
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                isExpanded = true
                            }
                            detent = .large
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "text.bubble")
                                Text("Add note")
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            nommHaptic(.light)
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                isExpanded = true
                            }
                            detent = .large
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                showImagePicker = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "camera")
                                Text("Add photo")
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .scrollDisabled(!isExpanded)
        .background {
            // Emoji keyboard lives outside ScrollView so it can always become first responder
            EmojiKeyboard(isPresented: $showEmojiKeyboard) { emoji in
                selectedEmoji = emoji
                nommHaptic(.light)
                bounceEmoji(emoji)
            }
            .frame(width: 1, height: 1)
            .opacity(0)
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemBackground))
        .sheet(isPresented: $showImagePicker) {
            ImagePicker { image in pendingPhoto = image }
        }
        .alert("Couldn't log visit", isPresented: $showError) {
            Button("OK") {}
        } message: {
            Text(viewModel.errorMessage ?? "Unknown error")
        }
        .alert("Photo rejected", isPresented: $showModerationError) {
            Button("OK") {}
        } message: {
            Text("This photo doesn't look quite right.")
        }
        .onChange(of: detent) { _, newDetent in
            if newDetent == .large && !isExpanded {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    isExpanded = true
                }
            }
        }
        .onChange(of: note) { _, new in
            if new.count > noteLimit { note = String(new.prefix(noteLimit)) }
        }
        .onChange(of: pendingPhoto) { _, photo in
            guard let photo else { return }
            Task {
                let ok = await ImageUploadService.shared.isAcceptable(photo)
                if ok { selectedPhoto = photo } else { showModerationError = true }
                pendingPhoto = nil
            }
        }
        .onAppear {
            pickerEmojis = buildPickerEmojis()
        }
    }

    // MARK: - Photo section

    @ViewBuilder
    private var photoSection: some View {
        if let photo = selectedPhoto {
            ZStack(alignment: .topTrailing) {
                Image(uiImage: photo)
                    .resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 14)).clipped()

                Button {
                    nommHaptic(.light)
                    selectedPhoto = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 4)
                        .padding(8)
                }
                .buttonStyle(.plain)
            }
        } else {
            Button {
                nommHaptic(.light)
                showImagePicker = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "camera")
                    Text("Add Photo")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(Color(.tertiarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Animations

    // Sequence: press-down (0.8) → overshoot (1.1) → settle (1.0)
    private func bounceEmoji(_ emoji: String) {
        withAnimation(.easeIn(duration: 0.06)) {
            emojiScales[emoji] = 0.8
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
                emojiScales[emoji] = 1.1
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                emojiScales[emoji] = 1.0
            }
        }
    }

    // MARK: - Capture

    private func capture() {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let pin = try await viewModel.saveCapture(
                    selection: selection,
                    userId: userId,
                    username: username,
                    avatarUrl: avatarUrl,
                    emojiRating: selectedEmoji,
                    note: trimmedNote.isEmpty ? nil : trimmedNote,
                    photo: selectedPhoto,
                    groupIds: groups.map { $0.id })
                if let emoji = selectedEmoji {
                    authViewModel.updateEmojiHistory(emoji)
                }
                // Success feedback
                nommHaptic(.medium)
                try? await Task.sleep(for: .milliseconds(100))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onCapture(pin)
                dismiss()
            } catch {
                viewModel.errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}
