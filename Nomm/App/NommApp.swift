import SwiftUI
import UserNotifications

@main
struct NommApp: App {
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var appNav = AppNavigation()
    @StateObject private var appDataStore = AppDataStore()
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @AppStorage("lastSeenCaptureCount") private var lastSeenCaptureCount = 0

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                switch authViewModel.authState {
                case .loading:
                    VStack(spacing: 16) {
                        Text("nomm.")
                            .font(.system(size: 56, weight: .black, design: .rounded))
                            .foregroundStyle(Color.nommOrange)
                        ProgressView()
                            .tint(Color.nommOrange)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))

                case .signIn:
                    if hasSeenOnboarding {
                        SignInView()
                            .environmentObject(authViewModel)
                    } else {
                        OnboardingView()
                            .environmentObject(authViewModel)
                    }

                case .needsUsername(let suggested):
                    UsernameSetupView(suggestedName: suggested)
                        .environmentObject(authViewModel)

                case .authenticated:
                    MainTabView()
                        .environmentObject(authViewModel)
                        .environmentObject(appNav)
                        .environmentObject(appDataStore)
                        .task(id: authViewModel.currentUser?.id) {
                            guard let user = authViewModel.currentUser else { return }
                            appDataStore.onNetworkError = { [weak appNav] msg in
                                guard appNav?.toastMessage == nil else { return }
                                appNav?.toastMessage = msg
                            }
                            await appDataStore.onAppLaunch(userId: user.id)
                            // Show group setup for new users with no groups
                            if appDataStore.groups.isEmpty {
                                appNav.showGroupSetup = true
                            }
                        }
                        .fullScreenCover(isPresented: $appNav.showGroupSetup) {
                            GroupSetupView()
                                .environmentObject(authViewModel)
                                .environmentObject(appNav)
                                .environmentObject(appDataStore)
                        }
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                guard url.scheme == "nomm",
                      url.host == "join",
                      let code = url.pathComponents.last,
                      !code.isEmpty, code != "/"
                else { return }
                appNav.selectedTab = 2
                appNav.deepLinkJoinCode = code.uppercased()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    // Clear badge on foreground
                    UNUserNotificationCenter.current().setBadgeCount(0)
                    lastSeenCaptureCount = appDataStore.captures.count
                    if let user = authViewModel.currentUser {
                        Task { await appDataStore.syncIfNeeded(userId: user.id) }
                    }
                case .background:
                    // Set badge to unseen captures since last foreground
                    let unseen = max(0, appDataStore.captures.count - lastSeenCaptureCount)
                    if unseen > 0 {
                        UNUserNotificationCenter.current().setBadgeCount(unseen)
                    }
                default:
                    break
                }
            }
            .task {
                // Request notification permission (for badge only — no alerts/sounds)
                let _ = try? await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.badge])
            }
        }
    }
}
