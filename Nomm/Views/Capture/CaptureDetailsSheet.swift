import SwiftUI
import MapKit

private let noteLimit = 40

struct CaptureDetailsSheet: View {
    let selection: VenueSelection
    let userId: UUID
    let username: String
    let avatarUrl: String?
    let groups: [GroupDTO]
    var userLocation: CLLocationCoordinate2D? = nil
    let onCapture: (CapturePin) -> Void

    @StateObject private var viewModel = CaptureViewModel()
    @Environment(\.dismiss) private var dismiss

    @State private var bitesRating = 0
    @State private var note = ""
    @State private var isExpanded = false
    @State private var detent: PresentationDetent = .height(240)
    @State private var selectedPhoto: UIImage? = nil
    @State private var showImagePicker = false
    @State private var pendingPhoto: UIImage? = nil
    @State private var showModerationError = false
    @State private var rateLimitMessage: String? = nil
    @State private var showError = false
    @State private var showSuccess = false
    @State private var celebrationScale: CGFloat = 0.3
    @State private var celebrationOpacity: CGFloat = 0
    @State private var capturedPin: CapturePin? = nil

    private var isNearby: Bool {
        guard let loc = userLocation else { return true } // allow if location unknown
        return selection.coordinate.distance(to: loc) <= CaptureViewModel.maxCaptureDistance
    }

    private var captureDisabled: Bool {
        viewModel.isSubmitting || rateLimitMessage != nil || !isNearby
    }

    private var tooFarMessage: String? {
        guard !isNearby, let loc = userLocation else { return nil }
        let dist = selection.coordinate.distance(to: loc)
        let text = dist < 1000
            ? String(format: "%.0f m away", dist)
            : String(format: "%.1f km away", dist / 1000)
        return "You're \(text) — get closer to capture"
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // ── Header ──────────────────────────────────────────────────────
                Text(selection.name)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(.top, 24)
                    .padding(.horizontal, 24)

                if let msg = rateLimitMessage {
                    Label(msg, systemImage: "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                } else if let msg = tooFarMessage {
                    Label(msg, systemImage: "location.slash")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.top, 6)
                }

                // ── Expanded details ────────────────────────────────────────────
                if isExpanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            // Bites rating
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Rate it")
                                    .font(.subheadline.weight(.semibold))
                                BitesSelector(rating: $bitesRating)
                            }

                            // Note
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    if note.isEmpty {
                                        Text("Quick note...")
                                            .foregroundStyle(.tertiary)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 8)
                                    }
                                    TextEditor(text: $note)
                                        .frame(minHeight: 52)
                                        .scrollContentBackground(.hidden)
                                }
                                .padding(12)
                                .background(Color(.tertiarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))

                                Text("\(noteLimit - note.count) left")
                                    .font(.caption2)
                                    .foregroundStyle(note.count > noteLimit - 10 ? Color.nommOrange : .secondary)
                            }

                            // Photo
                            photoSection
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                Spacer(minLength: 0)

                // ── Capture button ──────────────────────────────────────────────
                Button {
                    nommHaptic()
                    capture()
                } label: {
                    Group {
                        if viewModel.isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            HStack(spacing: 6) {
                                Text("Capture")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                if isNearby { Text("📍") }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(captureDisabled ? Color.nommOrange.opacity(0.35) : Color.nommOrange)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .shadow(color: Color.nommOrange.opacity(0.4), radius: 10, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(captureDisabled)
                .padding(.horizontal, 20)

                // ── Add details toggle ──────────────────────────────────────────
                if !isExpanded {
                    Button {
                        nommHaptic(.light)
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                            isExpanded = true
                        }
                        detent = .large
                    } label: {
                        HStack(spacing: 4) {
                            Text("Add details")
                                .font(.footnote.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                }

                Spacer().frame(height: 16)
            }

            // ── Celebration overlay ─────────────────────────────────────────────
            if showSuccess {
                ZStack {
                    Color(.systemBackground)
                        .opacity(celebrationOpacity * 0.95)
                        .ignoresSafeArea()

                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(Color.nommOrange)
                            .scaleEffect(celebrationScale)

                        Text("captured!")
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .foregroundStyle(Color.nommOrange)
                            .opacity(celebrationOpacity)

                        Text(selection.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .opacity(celebrationOpacity)

                        if selectedPhoto != nil, let pin = capturedPin, pin.photoUrl == nil {
                            Text("Photo couldn't upload — capture saved without it")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                                .opacity(celebrationOpacity)
                        }
                    }
                }
            }
        }
        .presentationDetents([.height(240), .large], selection: $detent)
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
        .task {
            guard let venueId = selection.existingVenueId else { return }
            rateLimitMessage = await viewModel.checkRateLimit(userId: userId, venueId: venueId)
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
                    Text("Add photo")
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

    // MARK: - Capture

    private func capture() {
        guard !viewModel.isSubmitting else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let rating: String? = bitesRating > 0 ? "\(bitesRating)" : nil
        Task {
            do {
                let pin = try await viewModel.saveCapture(
                    selection: selection,
                    userId: userId,
                    username: username,
                    avatarUrl: avatarUrl,
                    emojiRating: rating,
                    note: trimmedNote.isEmpty ? nil : trimmedNote,
                    photo: selectedPhoto,
                    groupIds: groups.map { $0.id })
                capturedPin = pin
                nommHaptic(.medium)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                showCelebration()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    onCapture(pin)
                    dismiss()
                }
            } catch {
                viewModel.errorMessage = error.localizedDescription
                showError = true
            }
        }
    }

    private func showCelebration() {
        showSuccess = true
        withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
            celebrationScale = 1.15
            celebrationOpacity = 1.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                celebrationScale = 1.0
            }
        }
    }
}

// MARK: - Bites rating selector (interactive)

struct BitesSelector: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...5, id: \.self) { i in
                Circle()
                    .fill(i <= rating ? Color.nommOrange : Color.nommOrange.opacity(0.15))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Text("🍴")
                            .font(.system(size: 14))
                            .opacity(i <= rating ? 1.0 : 0.3)
                    }
                    .onTapGesture {
                        nommHaptic(.light)
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) {
                            rating = rating == i ? 0 : i
                        }
                    }
            }
        }
    }
}

// MARK: - Compact bites display (for cards and feeds)

struct BitesDisplay: View {
    let rating: String?
    var size: CGFloat = 8

    private var numericRating: Int? {
        guard let r = rating, let n = Int(r), (1...5).contains(n) else { return nil }
        return n
    }

    var body: some View {
        if let n = numericRating {
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { i in
                    Circle()
                        .fill(i <= n ? Color.nommOrange : Color.nommOrange.opacity(0.2))
                        .frame(width: size, height: size)
                }
            }
        } else if let emoji = rating {
            Text(emoji)
        }
    }
}
