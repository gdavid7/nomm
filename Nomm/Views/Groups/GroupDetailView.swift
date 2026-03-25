import SwiftUI
import MapKit

struct GroupDetailView: View {
    let group: GroupDTO
    let currentUserId: UUID?
    let onLeave: () async -> Void

    @StateObject private var viewModel = GroupViewModel()
    @EnvironmentObject private var appNav: AppNavigation
    @Environment(\.dismiss) private var dismiss

    @State private var showLeaveAlert = false
    @State private var codeCopied = false
    @State private var activeTab = 0  // 0 = Members, 1 = Activity
    @State private var showEditSheet = false
    @State private var memberToRemove: MemberDetailDTO? = nil

    private var isAdmin: Bool {
        viewModel.members.contains { $0.user.id == currentUserId && $0.role == "admin" }
    }

    private var inviteURL: URL {
        let encoded = group.inviteCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? group.inviteCode
        return URL(string: "nomm://join/\(encoded)") ?? URL(string: "nomm://join/")!
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {

                // ── Share / invite ──────────────────────────────────────────────
                VStack(spacing: 12) {
                    ShareLink(
                        item: inviteURL,
                        subject: Text("Join \(group.name) on Nomm"),
                        message: Text("Tap to join my group on Nomm")
                    ) {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("Invite friends")
                                .font(.body.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .foregroundStyle(.white)
                        .background(Color.nommOrange)
                        .clipShape(Capsule())
                        .shadow(color: Color.nommOrange.opacity(0.4), radius: 8, x: 0, y: 3)
                    }
                    .buttonStyle(.plain)

                    // Invite code row
                    HStack {
                        Image(systemName: "number")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                        Text(group.inviteCode)
                            .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        Spacer()
                        Button {
                            nommHaptic(.light)
                            UIPasteboard.general.string = group.inviteCode
                            codeCopied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { codeCopied = false }
                        } label: {
                            Image(systemName: codeCopied ? "checkmark.circle.fill" : "doc.on.doc")
                                .foregroundStyle(codeCopied ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 20)

                // ── Top Spots leaderboard ────────────────────────────────────────
                if !viewModel.topSpots.isEmpty {
                    TopSpotsCard(spots: viewModel.topSpots, groupColor: Color(hex: group.colorHex))
                }

                // ── Custom tab picker ─────────────────────────────────────────
                HStack(spacing: 4) {
                    ForEach(["Members", "Activity"], id: \.self) { tab in
                        let index = tab == "Members" ? 0 : 1
                        Button {
                            nommHaptic(.light)
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                activeTab = index
                            }
                        } label: {
                            Text(tab)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(activeTab == index ? .white : .secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(activeTab == index ? Color(hex: group.colorHex) : Color.clear)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(Color(.secondarySystemBackground))
                .clipShape(Capsule())
                .padding(.horizontal, 20)

                // ── Swipeable tab content ───────────────────────────────────────
                TabView(selection: $activeTab) {
                    // Members page
                    Group {
                        if viewModel.members.isEmpty {
                            emptyState(emoji: "👤", text: "No members yet")
                        } else {
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 3),
                                spacing: 24
                            ) {
                                ForEach(viewModel.members, id: \.user.id) { member in
                                    VStack(spacing: 8) {
                                        InitialsAvatarView(username: member.user.username, diameter: 56, avatarUrl: member.user.avatarUrl)
                                        Text(member.user.username)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        if member.role == "admin" {
                                            Text("admin")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(Color.nommOrange)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.nommOrange.opacity(0.15), in: Capsule())
                                        }
                                    }
                                    .contextMenu {
                                        if isAdmin && member.user.id != currentUserId {
                                            Button(role: .destructive) {
                                                memberToRemove = member
                                            } label: {
                                                Label("Remove from group", systemImage: "person.badge.minus")
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                    .tag(0)

                    // Activity page
                    Group {
                        if viewModel.feedItems.isEmpty {
                            emptyState(emoji: "📍", text: "No captures yet — be the first")
                        } else {
                            VStack(spacing: 0) {
                                ForEach(viewModel.feedItems) { item in
                                    Button {
                                        nommHaptic(.light)
                                        appNav.jumpToCaptureId = item.id
                                        appNav.selectedTab = 1
                                    } label: {
                                        FeedRow(item: item)
                                    }
                                    .buttonStyle(.plain)

                                    if item.id != viewModel.feedItems.last?.id {
                                        Divider()
                                            .padding(.leading, 74)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal, 20)
                        }
                    }
                    .tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(minHeight: 300)
                .animation(.spring(response: 0.35, dampingFraction: 0.7), value: activeTab)

                // ── Leave group ──────────────────────────────────────────────────
                if currentUserId != nil {
                    Button(role: .destructive) {
                        nommHaptic()
                        showLeaveAlert = true
                    } label: {
                        Text("Leave group")
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                }
            }
            .padding(.top, 20)
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if isAdmin {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        nommHaptic(.light)
                        showEditSheet = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            EditGroupSheet(group: group) { name, color in
                try await viewModel.updateGroup(groupId: group.id, name: name, colorHex: color)
                await onLeave() // refreshes group list in parent
            }
        }
        .alert("Remove member?", isPresented: Binding(
            get: { memberToRemove != nil },
            set: { if !$0 { memberToRemove = nil } }
        )) {
            Button("Remove", role: .destructive) {
                guard let member = memberToRemove else { return }
                Task {
                    try? await viewModel.removeMember(groupId: group.id, userId: member.user.id)
                    memberToRemove = nil
                }
            }
            Button("Cancel", role: .cancel) { memberToRemove = nil }
        } message: {
            if let member = memberToRemove {
                Text("Remove \(member.user.username) from \(group.name)?")
            }
        }
        .alert("Leave \"\(group.name)\"?", isPresented: $showLeaveAlert) {
            Button("Leave", role: .destructive) {
                guard let uid = currentUserId else { return }
                Task {
                    try? await viewModel.leaveGroup(groupId: group.id, userId: uid)
                    await onLeave()
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .refreshable {
            async let m: () = viewModel.fetchMembers(groupId: group.id)
            async let f: () = viewModel.fetchFeed(groupId: group.id)
            _ = await (m, f)
        }
        .task {
            async let m: () = viewModel.fetchMembers(groupId: group.id)
            async let f: () = viewModel.fetchFeed(groupId: group.id)
            _ = await (m, f)
        }
    }

    @ViewBuilder
    private func emptyState(emoji: String, text: String) -> some View {
        VStack(spacing: 12) {
            Text(emoji).font(.system(size: 44))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - Top Spots leaderboard card

private struct TopSpotsCard: View {
    let spots: [GroupTopSpot]
    let groupColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Top Spots")
                    .font(.system(size: 17, weight: .black, design: .rounded))
                Spacer()
                Text("🏆")
                    .font(.title3)
            }
            .padding(.horizontal, 20)

            VStack(spacing: 0) {
                ForEach(Array(spots.enumerated()), id: \.offset) { index, spot in
                    TopSpotRow(rank: index + 1, spot: spot)
                    if index < spots.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 20)
        }
    }
}

private struct TopSpotRow: View {
    let rank: Int
    let spot: GroupTopSpot

    private var rankColor: Color {
        switch rank {
        case 1: return Color(hex: "FFD700")  // gold
        case 2: return Color(hex: "C0C0C0")  // silver
        case 3: return Color(hex: "CD7F32")  // bronze
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Rank badge
            Text("\(rank)")
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(rankColor)
                .frame(width: 28, alignment: .center)

            // Venue name
            Text(spot.venueName)
                .font(.body.weight(.semibold))
                .lineLimit(1)

            Spacer(minLength: 8)

            // Most recent rating
            if let rating = spot.latestEmoji {
                BitesDisplay(rating: rating, size: 8)
            }

            // Visit count pill
            Text("\(spot.count) \(spot.count == 1 ? "visit" : "visits")")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.nommOrange)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Feed row

private struct FeedRow: View {
    let item: GroupFeedItem

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            InitialsAvatarView(username: item.user.username, diameter: 46, avatarUrl: item.user.avatarUrl)

            VStack(alignment: .leading, spacing: 5) {
                (Text(item.user.username).fontWeight(.bold)
                 + Text(" captured ").foregroundColor(.secondary)
                 + Text(item.venue.name).fontWeight(.semibold))
                    .font(.subheadline)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    Text(nommRelativeTimestamp(item.visitedAt))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let rating = item.emojiRating {
                        BitesDisplay(rating: rating, size: 6)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

}

// MARK: - Edit Group Sheet

private let editColorPalette = [
    "FF6B35", "E53935", "D81B60", "8E24AA",
    "1E88E5", "00897B", "43A047", "F4C430",
    "546E7A", "1A1A1A",
]

private struct EditGroupSheet: View {
    let group: GroupDTO
    let onSave: (String?, String?) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selectedHex: String
    @State private var isSaving = false

    init(group: GroupDTO, onSave: @escaping (String?, String?) async throws -> Void) {
        self.group = group
        self.onSave = onSave
        _name = State(initialValue: group.name)
        _selectedHex = State(initialValue: group.colorHex)
    }

    private var hasChanges: Bool {
        name.trimmingCharacters(in: .whitespaces) != group.name || selectedHex != group.colorHex
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Preview
                    ZStack {
                        Circle()
                            .fill(Color(hex: selectedHex))
                            .frame(width: 72, height: 72)
                        Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    // Name
                    TextField("Group name", text: $name)
                        .font(.body.weight(.semibold))
                        .padding()
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    // Color picker
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                        ForEach(editColorPalette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 44, height: 44)
                                .overlay {
                                    if hex == selectedHex {
                                        Circle().strokeBorder(.white, lineWidth: 3)
                                    }
                                }
                                .onTapGesture {
                                    nommHaptic(.light)
                                    selectedHex = hex
                                }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Edit Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        Task {
                            let newName = name.trimmingCharacters(in: .whitespaces) != group.name
                                ? name.trimmingCharacters(in: .whitespaces) : nil
                            let newColor = selectedHex != group.colorHex ? selectedHex : nil
                            try? await onSave(newName, newColor)
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(!hasChanges || name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                    .fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
