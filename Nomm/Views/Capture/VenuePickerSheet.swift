import SwiftUI
import CoreLocation

struct VenuePickerSheet: View {
    let userLocation: CLLocationCoordinate2D?
    let onSelect: (VenueSelection) -> Void

    @StateObject private var viewModel = CaptureViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    /// All venues merged and sorted by distance — Apple Maps + Supabase custom.
    private var allVenues: [MergedVenue] {
        var result: [MergedVenue] = []
        for item in viewModel.searchResults {
            result.append(MergedVenue(
                id: "a_\(item.id)",
                name: item.name,
                distance: userLocation.map { item.coordinate.distance(to: $0) },
                selection: VenueSelection(
                    name: item.name,
                    coordinate: item.coordinate,
                    applePlaceId: item.applePlaceId,
                    address: item.address,
                    existingVenueId: nil
                )
            ))
        }
        for venue in viewModel.customVenues {
            result.append(MergedVenue(
                id: "db_\(venue.id.uuidString)",
                name: venue.name,
                distance: userLocation.map { venue.coordinate.distance(to: $0) },
                selection: VenueSelection(
                    name: venue.name,
                    coordinate: venue.coordinate,
                    applePlaceId: venue.applePlaceId,
                    address: venue.address,
                    existingVenueId: venue.id
                )
            ))
        }
        result.sort { ($0.distance ?? .infinity) < ($1.distance ?? .infinity) }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Where'd you eat?")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 12)

            // Search field
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search restaurants...", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            // Results
            ZStack {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(allVenues) { item in
                            Button {
                                nommHaptic(.light)
                                onSelect(item.selection)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Text("\u{1F37D}")
                                        .font(.title3)
                                        .frame(width: 36, height: 36)
                                        .background(Color(.tertiarySystemBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    Text(item.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    if let dist = item.distanceText {
                                        Text(dist)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider().padding(.leading, 68)
                        }
                    }
                }

                if viewModel.isSearching {
                    ProgressView()
                        .tint(Color.nommOrange)
                } else if allVenues.isEmpty {
                    VStack(spacing: 12) {
                        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text("\u{1F37D}\u{FE0F}").font(.system(size: 44))
                            Text("No restaurants nearby")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                            Text("Try searching by name")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("\u{1F50D}").font(.system(size: 44))
                            Text("No results")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                            Text("Try a different name or\nadd it manually below")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
            }

            manualAddFooter
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: searchText) { _, query in
            viewModel.scheduleSearch(query: query, near: userLocation)
        }
        .task {
            await viewModel.search(query: "", near: userLocation)
        }
    }

    @ViewBuilder
    private var manualAddFooter: some View {
        if userLocation != nil {
            let trimmed = searchText.trimmingCharacters(in: .whitespaces)
            let label = trimmed.isEmpty
                ? "Can't find it? Search by name above"
                : "Add \"\(trimmed)\" manually"
            Button {
                guard !trimmed.isEmpty, let loc = userLocation else { return }
                onSelect(VenueSelection(
                    name: trimmed,
                    coordinate: loc,
                    applePlaceId: nil,
                    address: nil,
                    existingVenueId: nil
                ))
                dismiss()
            } label: {
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(trimmed.isEmpty ? Color.secondary.opacity(0.5) : Color.orange)
                    .padding(.vertical, 12)
            }
            .disabled(trimmed.isEmpty)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial)
        }
    }
}

// MARK: - Local merged venue model

private struct MergedVenue: Identifiable {
    let id: String
    let name: String
    let distance: CLLocationDistance?
    let selection: VenueSelection

    var distanceText: String? {
        guard let m = distance else { return nil }
        return m < 1000 ? String(format: "%.0f m", m) : String(format: "%.1f km", m / 1000)
    }
}
