import SwiftUI

// MARK: - Snapchat-style tab container

/// Custom tab container that replaces the standard TabView.
/// Layout: ForYou(0) | Map(1) | Groups(2) — Map is center/home.
/// Supports interactive edge-swipe transitions with spring animation.
/// Gesture velocity carries into the transition for physical feel.
struct MainTabView: View {
    @EnvironmentObject private var appNav: AppNavigation
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width

            ZStack(alignment: .bottom) {
                // ── Tab pages (all rendered, positioned by offset) ──────────────
                forYouPage(width: width)
                mapPage(width: width)
                groupsPage(width: width)

                // ── Edge swipe overlay (UIKit-based) ───────────────────────────
                EdgeSwipeView(
                    leftEdgeEnabled: canSwipeRight,   // left edge = swipe right = previous tab
                    rightEdgeEnabled: canSwipeLeft,    // right edge = swipe left = next tab
                    onDragChanged: { translation in
                        // Rubber band at bounds
                        if (appNav.selectedTab == 0 && translation > 0) ||
                           (appNav.selectedTab == 2 && translation < 0) {
                            dragOffset = translation * 0.15
                        } else {
                            dragOffset = translation
                        }
                    },
                    onSwipeCompleted: { edge, velocity in
                        completeSwipe(edge: edge, screenWidth: width, velocity: velocity)
                    },
                    onDragCancelled: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                            dragOffset = 0
                        }
                    }
                )
                .ignoresSafeArea()

                // ── Custom tab bar ─────────────────────────────────────────────
                SnapTabBar(selection: $appNav.selectedTab, onReselect: handleReselect)

                // ── Network error toast ───────────────────────────────────────
                if let toast = appNav.toastMessage {
                    VStack {
                        NommToast(message: toast)
                            .padding(.horizontal, 20)
                            .padding(.top, 60)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .onAppear {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                    withAnimation(.easeOut(duration: 0.3)) {
                                        appNav.toastMessage = nil
                                    }
                                }
                            }
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: appNav.toastMessage)
    }

    // MARK: - Tab pages

    private func forYouPage(width: CGFloat) -> some View {
        NavigationStack { RecommendationsView() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(x: pageOffset(index: 0, width: width))
            .allowsHitTesting(appNav.selectedTab == 0 && dragOffset == 0)
    }

    private func mapPage(width: CGFloat) -> some View {
        MapView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(x: pageOffset(index: 1, width: width))
            .allowsHitTesting(appNav.selectedTab == 1 && dragOffset == 0)
    }

    private func groupsPage(width: CGFloat) -> some View {
        NavigationStack(path: $appNav.groupsNavPath) { GroupsView() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(x: pageOffset(index: 2, width: width))
            .allowsHitTesting(appNav.selectedTab == 2 && dragOffset == 0)
    }

    // MARK: - Offset math

    private func pageOffset(index: Int, width: CGFloat) -> CGFloat {
        CGFloat(index - appNav.selectedTab) * width + dragOffset
    }

    // MARK: - Swipe logic

    /// Left edge enabled (swipe right → previous tab) when there IS a previous tab.
    /// Disabled on Groups tab when a detail is pushed (let NavigationStack back gesture work).
    private var canSwipeRight: Bool {
        guard appNav.selectedTab > 0 else { return false }
        if appNav.selectedTab == 2 { return appNav.groupsNavPath.isEmpty }
        return true
    }

    /// Right edge enabled (swipe left → next tab) when there IS a next tab.
    private var canSwipeLeft: Bool { appNav.selectedTab < 2 }

    private func completeSwipe(edge: EdgeSwipeView.Edge, screenWidth: CGFloat, velocity: CGFloat) {
        // Faster swipe → shorter spring response for velocity carry-through
        let speed = abs(velocity)
        let response: CGFloat = speed > 1000 ? 0.25 : speed > 500 ? 0.3 : 0.35
        let spring = Animation.spring(response: response, dampingFraction: 0.7)

        switch edge {
        case .left:
            // Swiped from left edge rightward → go to previous tab
            guard appNav.selectedTab > 0 else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { dragOffset = 0 }
                return
            }
            appNav.selectedTab -= 1
            dragOffset -= screenWidth  // compensate for instant tab change
            withAnimation(spring) { dragOffset = 0 }

        case .right:
            // Swiped from right edge leftward → go to next tab
            guard appNav.selectedTab < 2 else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { dragOffset = 0 }
                return
            }
            appNav.selectedTab += 1
            dragOffset += screenWidth  // compensate for instant tab change
            withAnimation(spring) { dragOffset = 0 }
        }
    }

    // MARK: - Tab re-select (tap active tab → refresh)

    private func handleReselect(_ tab: Int) {
        nommHaptic(.light)
        if tab == 1 {
            // Map tab re-select: refresh captures
            appNav.mapNeedsRefresh = true
        }
    }
}

// MARK: - Custom tab bar

private struct SnapTabBar: View {
    @Binding var selection: Int
    let onReselect: (Int) -> Void

    private let items: [(icon: String, title: String)] = [
        ("star.fill", "My Nomm"),
        ("map.fill", "Map"),
        ("person.3.fill", "Groups"),
    ]

    var body: some View {
        HStack {
            ForEach(0..<3, id: \.self) { index in
                Button {
                    if selection == index {
                        onReselect(index)
                    } else {
                        nommHaptic(.light)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                            selection = index
                        }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: items[index].icon)
                            .font(.system(size: 22))
                            .frame(height: 24)
                        Text(items[index].title)
                            .font(.caption2)
                    }
                    .foregroundStyle(selection == index ? Color.nommOrange : .secondary)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(items[index].title)
                .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: .bottom)
    }
}

// MARK: - Lightweight network error toast

private struct NommToast: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.nommOrange)
            Text(message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
    }
}
