import SwiftUI

/// Shown after username setup for new users.
/// Guides them to create their first group and invite friends.
struct GroupSetupView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var appNav: AppNavigation
    @EnvironmentObject private var appDataStore: AppDataStore

    @State private var showCreate = false
    @State private var showJoin = false
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 20) {
                Text("nomm.")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(Color.nommOrange)

                Text("welcome, @\(authViewModel.currentUser?.username ?? "")")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)

                Text("Nomm is better with friends.\nCreate a group to get started.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)
            }

            Spacer()

            VStack(spacing: 12) {
                // Create group
                Button {
                    nommHaptic()
                    showCreate = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.3.fill")
                            .font(.subheadline)
                        Text("Create a group")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .foregroundStyle(.white)
                    .background(Color.nommOrange)
                    .clipShape(Capsule())
                    .shadow(color: Color.nommOrange.opacity(0.4), radius: 10, x: 0, y: 4)
                }
                .buttonStyle(.plain)

                // Join with code
                Button {
                    nommHaptic(.light)
                    showJoin = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "number")
                            .font(.subheadline)
                        Text("Join with a code")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(.primary)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                // Skip
                Button {
                    nommHaptic(.light)
                    dismiss()
                } label: {
                    Text("I'll do this later")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 60)
        }
        .sheet(isPresented: $showCreate) {
            if let user = authViewModel.currentUser {
                CreateGroupView { name, color in
                    let vm = GroupViewModel()
                    try await vm.createGroup(name: name, colorHex: color, userId: user.id)
                    await appDataStore.fetchGroups(userId: user.id)
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showJoin) {
            if let user = authViewModel.currentUser {
                JoinGroupView(onJoin: { code in
                    let vm = GroupViewModel()
                    try await vm.joinGroup(code: code, userId: user.id)
                    await appDataStore.fetchGroups(userId: user.id)
                    dismiss()
                })
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.2)) {
                appeared = true
            }
        }
    }

    private func dismiss() {
        appNav.showGroupSetup = false
    }
}
