import SwiftUI
import CoreLocation

struct VenuePickerSheet: View {
    let userLocation: CLLocationCoordinate2D?
    let onSelect: (VenueSelection) -> Void

    @StateObject private var viewModel = CaptureViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    /// All venues merged and sorted by distance — Google Places + Supabase custom.
    private var allVenues: [MergedVenue] {
        var result: [MergedVenue] = []
        for spot in viewModel.googleResults {
            result.append(MergedVenue(
                id: "g_\(spot.id)",
                name: spot.name,
                distance: userLocation.map { spot.coordinate.distance(to: $0) },
                selection: VenueSelection(
                    name: spot.name,
                    coordinate: spot.coordinate,
                    googlePlaceId: spot.id,
                    address: spot.address,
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
                    googlePlaceId: venue.googlePlaceId,
                    address: venue.address,
                    existingVenueId: venue.id
                )
            ))
        }
        result.sort { ($0.distance ?? .infinity) < ($1.distance ?? .infinity) }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(allVenues) { item in
                    Button {
                        nommHaptic(.light)
                        onSelect(item.selection)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Text("🍽")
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
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .overlay {
                if viewModel.isSearching {
                    ProgressView()
                        .tint(Color.nommOrange)
                } else if allVenues.isEmpty {
                    VStack(spacing: 12) {
                        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text("🍽️").font(.system(size: 44))
                            Text("No restaurants nearby")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                            Text("Try searching by name")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("🔍").font(.system(size: 44))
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
            .safeAreaInset(edge: .bottom) { manualAddFooter }
            .searchable(text: $searchText,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search restaurants…")
            .onChange(of: searchText) { _, query in
                viewModel.scheduleSearch(query: query, near: userLocation)
            }
            .navigationTitle("Where'd you eat?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
                    googlePlaceId: nil,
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
