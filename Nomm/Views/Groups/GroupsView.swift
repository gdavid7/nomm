import SwiftUI

struct GroupsView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var appNav: AppNavigation
    @StateObject private var viewModel = GroupViewModel()

    @State private var selectedGroupId: UUID? = nil
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var deepLinkCode = ""
    @State private var showManagement = false
    @State private var fullScreenPhoto: PhotoURL? = nil

    private struct PhotoURL: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.groups.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        groupSwitcher
                            .padding(.top, 8)
                            .padding(.bottom, 16)

                        if viewModel.groups.isEmpty {
                            noGroupsEmpty
                        } else if viewModel.feedCaptures.isEmpty && !viewModel.isFeedLoading {
                            feedEmpty
                        } else {
                            feedContent
                        }

                        if !viewModel.groups.isEmpty {
                            managementSection
                                .padding(.top, 24)
                                .padding(.bottom, 80)
                        }
                    }
                }
                .refreshable { await refresh() }
            }
        }
        .navigationTitle("Groups")
        .sheet(isPresented: $showCreate) {
            if let user = authViewModel.currentUser {
                CreateGroupView { name, color in
                    try await viewModel.createGroup(name: name, colorHex: color, userId: user.id)
                    await viewModel.fetchGroups(userId: user.id)
                    await viewModel.fetchMemberCounts()
                    viewModel.resetFeed()
                    await viewModel.fetchFeedCaptures(userId: user.id, groupId: selectedGroupId)
                }
            }
        }
        .sheet(isPresented: $showJoin, onDismiss: { deepLinkCode = "" }) {
            if let user = authViewModel.currentUser {
                JoinGroupView(onJoin: { code in
                    try await viewModel.joinGroup(code: code, userId: user.id)
                    await viewModel.fetchGroups(userId: user.id)
                    await viewModel.fetchMemberCounts()
                    viewModel.resetFeed()
                    await viewModel.fetchFeedCaptures(userId: user.id, groupId: selectedGroupId)
                }, prefillCode: deepLinkCode)
            }
        }
        .fullScreenCover(item: $fullScreenPhoto) { photo in
            FullScreenPhotoView(url: photo.url)
        }
        .onChange(of: appNav.deepLinkJoinCode) { _, code in
            guard let code else { return }
            deepLinkCode = code
            appNav.deepLinkJoinCode = nil
            showJoin = true
        }
        .navigationDestination(for: GroupDTO.self) { group in
            GroupDetailView(
                group: group,
                currentUserId: authViewModel.currentUser?.id
            ) {
                if let user = authViewModel.currentUser {
                    await viewModel.fetchGroups(userId: user.id)
                    await viewModel.fetchMemberCounts()
                }
            }
        }
        .task {
            guard let user = authViewModel.currentUser else { return }
            await viewModel.fetchGroups(userId: user.id)
            async let f: () = viewModel.fetchFeedCaptures(userId: user.id, groupId: nil)
            async let c: () = viewModel.fetchMemberCounts()
            await (f, c)
        }
    }

    // MARK: - Group Switcher

    private var groupSwitcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                // "All"
                SwitcherCircle(
                    label: "All",
                    color: .nommOrange,
                    isSelected: selectedGroupId == nil
                ) {
                    Image(systemName: "globe")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                } onTap: {
                    selectGroup(nil)
                }

                // Each group
                ForEach(viewModel.groups) { group in
                    SwitcherCircle(
                        label: group.name,
                        color: Color(hex: group.colorHex),
                        isSelected: selectedGroupId == group.id
                    ) {
                        Text(String(group.name.prefix(1)).uppercased())
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                    } onTap: {
                        selectGroup(group.id)
                    }
                }

                // + button (menu with create / join)
                Menu {
                    Button {
                        nommHaptic(.light)
                        showCreate = true
                    } label: {
                        Label("New group", systemImage: "plus")
                    }
                    Button {
                        nommHaptic(.light)
                        showJoin = true
                    } label: {
                        Label("Join with code", systemImage: "number")
                    }
                } label: {
                    VStack(spacing: 6) {
                        Circle()
                            .strokeBorder(Color(.systemGray3), lineWidth: 1.5)
                            .frame(width: 56, height: 56)
                            .overlay {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        Text("New")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Feed Content

    private var feedContent: some View {
        LazyVStack(spacing: 12) {
            ForEach(viewModel.feedCaptures) { item in
                FeedCardView(
                    item: item,
                    groups: viewModel.groups,
                    onPhotoTap: { url in
                        fullScreenPhoto = PhotoURL(url: url)
                    },
                    onVenueTap: {
                        nommHaptic(.light)
                        appNav.jumpToCaptureId = item.id
                        appNav.selectedTab = 1
                    }
                )
                .onAppear {
                    if item.id == viewModel.feedCaptures.last?.id,
                       viewModel.hasMoreFeed {
                        Task {
                            if let user = authViewModel.currentUser {
                                await viewModel.loadMoreFeedCaptures(
                                    userId: user.id, groupId: selectedGroupId)
                            }
                        }
                    }
                }
            }

            if viewModel.isFeedLoading {
                ProgressView()
                    .padding(.vertical, 20)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Empty States

    private var noGroupsEmpty: some View {
        VStack(spacing: 16) {
            Text("👥").font(.system(size: 64))
            Text("No groups yet")
                .font(.system(size: 22, weight: .black, design: .rounded))
            Text("Create a group or join one\nto see what your friends are eating.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Button {
                    nommHaptic(.light)
                    showCreate = true
                } label: {
                    Text("Create")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.nommOrange)
                        .clipShape(Capsule())
                }

                Button {
                    nommHaptic(.light)
                    showJoin = true
                } label: {
                    Text("Join")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private var feedEmpty: some View {
        VStack(spacing: 16) {
            Text("🍽").font(.system(size: 64))

            if let groupId = selectedGroupId,
               let group = viewModel.groups.first(where: { $0.id == groupId }) {
                Text("nobody in \(group.name) has eaten anywhere. embarrassing.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("nobody's eaten anywhere apparently.\nfix that.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                nommHaptic()
                appNav.selectedTab = 1
            } label: {
                Text("capture something")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.nommOrange)
                    .clipShape(Capsule())
                    .shadow(color: Color.nommOrange.opacity(0.4), radius: 10, x: 0, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 40)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    // MARK: - Management Section

    private var managementSection: some View {
        VStack(spacing: 0) {
            Button {
                nommHaptic(.light)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    showManagement.toggle()
                }
            } label: {
                HStack {
                    Text("Your Groups")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showManagement ? 90 : 0))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .buttonStyle(.plain)

            if showManagement {
                VStack(spacing: 0) {
                    ForEach(viewModel.groups) { group in
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Color(hex: group.colorHex))
                                .frame(width: 10, height: 10)

                            Text(group.name)
                                .font(.body.weight(.semibold))

                            Spacer()

                            if let count = viewModel.memberCounts[group.id] {
                                Text("\(count) \(count == 1 ? "member" : "members")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            NavigationLink(value: group) {
                                Text("Manage")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.nommOrange)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if group.id != viewModel.groups.last?.id {
                            Divider().padding(.leading, 38)
                        }
                    }

}
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Helpers

    private func selectGroup(_ groupId: UUID?) {
        guard selectedGroupId != groupId else { return }
        nommHaptic(.light)
        selectedGroupId = groupId
        viewModel.resetFeed()
        Task {
            if let user = authViewModel.currentUser {
                await viewModel.fetchFeedCaptures(userId: user.id, groupId: groupId)
            }
        }
    }

    private func refresh() async {
        guard let user = authViewModel.currentUser else { return }
        await viewModel.fetchGroups(userId: user.id)
        viewModel.resetFeed()
        async let f: () = viewModel.fetchFeedCaptures(userId: user.id, groupId: selectedGroupId)
        async let c: () = viewModel.fetchMemberCounts()
        await (f, c)
    }
}

// MARK: - Switcher Circle

private struct SwitcherCircle<Icon: View>: View {
    let label: String
    let color: Color
    let isSelected: Bool
    @ViewBuilder let icon: () -> Icon
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack {
                    // Orange ring when selected, clear ring when not (reserves space)
                    Circle()
                        .strokeBorder(isSelected ? Color.nommOrange : .clear, lineWidth: 2.5)
                        .frame(width: 62, height: 62)

                    Circle()
                        .fill(color)
                        .frame(width: 56, height: 56)
                        .overlay { icon() }
                }
                .frame(width: 62, height: 62)

                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(width: 62)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Feed Card

private struct FeedCardView: View {
    let item: FeedCapture
    let groups: [GroupDTO]
    let onPhotoTap: (URL) -> Void
    let onVenueTap: () -> Void

    @State private var appeared = false

    private var group: GroupDTO? {
        guard let gid = item.captureGroups.first?.groupId else { return nil }
        return groups.first { $0.id == gid }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // Header: avatar + username + timestamp + group pill
            HStack(spacing: 10) {
                InitialsAvatarView(
                    username: item.user.username,
                    diameter: 40,
                    avatarUrl: item.user.avatarUrl
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.user.username)
                            .font(.subheadline.weight(.bold))
                        Text(nommRelativeTimestamp(item.visitedAt))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }

                    if let group {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: group.colorHex))
                                .frame(width: 6, height: 6)
                            Text(group.name)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color(hex: group.colorHex))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(hex: group.colorHex).opacity(0.12), in: Capsule())
                    }
                }

                Spacer()
            }
            .padding(14)

            // Photo (skip entirely if none)
            if let urlStr = item.photoUrl, let url = URL(string: urlStr) {
                Button { onPhotoTap(url) } label: {
                    CachedAsyncRect(url: url, height: 240) { EmptyView() }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            // Venue name (tappable → map) + emoji
            HStack(spacing: 8) {
                Button(action: onVenueTap) {
                    Text(item.venue.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.nommOrange)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)

                if let emoji = item.emojiRating {
                    Text(emoji).font(.title2)
                }

                Spacer()
            }
            .padding(.horizontal, 14)

            // Note
            if let note = item.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
            }

            Spacer().frame(height: 14)
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 12)
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                appeared = true
            }
        }
    }
}

// MARK: - Full Screen Photo Viewer

private struct FullScreenPhotoView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in scale = lastScale * value }
                            .onEnded { _ in
                                lastScale = scale
                                if scale < 1 {
                                    withAnimation(.spring()) { scale = 1; lastScale = 1 }
                                }
                                if scale > 5 {
                                    withAnimation(.spring()) { scale = 5; lastScale = 5 }
                                }
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring()) {
                            if scale > 1 { scale = 1; lastScale = 1 }
                            else { scale = 2.5; lastScale = 2.5 }
                        }
                    }
            } else {
                ProgressView().tint(.white)
            }

            VStack {
                HStack {
                    Spacer()
                    Button {
                        nommHaptic(.light)
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 28))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding()
                }
                Spacer()
            }
        }
        .task {
            let screenWidth = await MainActor.run { UIScreen.main.bounds.width }
            image = try? await ImageCache.shared.load(url, diameter: screenWidth)
        }
    }
}

