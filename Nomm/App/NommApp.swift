import SwiftUI

@main
struct NommApp: App {
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var appNav = AppNavigation()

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
                    SignInView()
                        .environmentObject(authViewModel)

                case .needsUsername(let suggested):
                    UsernameSetupView(suggestedName: suggested)
                        .environmentObject(authViewModel)

                case .authenticated:
                    MainTabView()
                        .environmentObject(authViewModel)
                        .environmentObject(appNav)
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
        }
    }
}
