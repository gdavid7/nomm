import SwiftUI

struct RecommendationsView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var appNav: AppNavigation
    @StateObject private var viewModel = ForYouViewModel()

    var body: some View {
        Group {
            if viewModel.isLoading {
                ProgressView()
            } else if viewModel.captures.isEmpty {
                VStack(spacing: 16) {
                    Text("🍽️")
                        .font(.system(size: 64))
                    Text("your food story starts here")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                    Text("Capture your first spot and\nwe'll track your vibe.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button {
                        nommHaptic(.light)
                        appNav.selectedTab = 1
                    } label: {
                        Text("Go capture something")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Color.nommOrange)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 40)
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 24) {

                        // Stat cards
                        HStack(spacing: 12) {
                            StatCard(value: "\(viewModel.totalCount)", label: "total\nvisits")
                            StatCard(value: "\(viewModel.thisMonthCount)", label: "this\nmonth")
                            StatCard(value: "\(viewModel.uniqueVenueCount)", label: "unique\nspots")
                        }
                        .padding(.horizontal, 20)

                        // Emoji vibe
                        if !viewModel.emojiBreakdown.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                SectionHeader(title: "Your vibe")
                                HStack(spacing: 0) {
                                    ForEach(viewModel.emojiBreakdown, id: \.emoji) { item in
                                        VStack(spacing: 6) {
                                            Text(item.emoji).font(.system(size: 38))
                                            Text("\(item.count)")
                                                .font(.system(size: 15, weight: .black, design: .rounded))
                                            Text(item.count == 1 ? "time" : "times")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                                .padding(.vertical, 16)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .padding(.horizontal, 20)
                        }

                        // Top spots
                        if !viewModel.topVenues.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                SectionHeader(title: "Your top spots")
                                VStack(spacing: 0) {
                                    ForEach(Array(viewModel.topVenues.enumerated()), id: \.offset) { index, venue in
                                        HStack(spacing: 14) {
                                            Text("\(index + 1)")
                                                .font(.system(size: 13, weight: .black, design: .rounded))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 20)
                                            Text(venue.name)
                                                .font(.body.weight(.medium))
                                            Spacer()
                                            Text("\(venue.count)×")
                                                .font(.subheadline.weight(.black))
                                                .foregroundStyle(Color.nommOrange)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 14)
                                        if index < viewModel.topVenues.count - 1 {
                                            Divider().padding(.leading, 50)
                                        }
                                    }
                                }
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .padding(.horizontal, 20)
                        }

                        // Recent visits
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Recent visits")
                            VStack(spacing: 0) {
                                ForEach(viewModel.captures.prefix(15)) { capture in
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(capture.venue.name)
                                                .font(.body.weight(.semibold))
                                            Text(capture.visitedAt, style: .relative)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if let emoji = capture.emojiRating {
                                            Text(emoji).font(.title2)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .contextMenu {
                                        Button {
                                            nommHaptic(.light)
                                            appNav.jumpToCaptureId = capture.id
                                            appNav.selectedTab = 1
                                        } label: {
                                            Label("Show on map", systemImage: "map")
                                        }
                                    }
                                    if capture.id != viewModel.captures.prefix(15).last?.id {
                                        Divider().padding(.leading, 16)
                                    }
                                }
                            }
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .padding(.horizontal, 20)

                        Spacer(minLength: 20)
                    }
                    .padding(.top, 12)
                }
            }
        }
        .navigationTitle("My Nomm")
        .refreshable {
            if let user = authViewModel.currentUser {
                await viewModel.fetch(userId: user.id)
            }
        }
        .onAppear {
            if let user = authViewModel.currentUser {
                Task { await viewModel.fetch(userId: user.id) }
            }
        }
    }
}

private struct StatCard: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundStyle(Color.nommOrange)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 17, weight: .black, design: .rounded))
    }
}
