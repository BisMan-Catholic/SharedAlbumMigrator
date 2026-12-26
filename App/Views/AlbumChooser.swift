import MigratorCore
import SwiftUI

/// A group of albums in the chooser.
struct AlbumChooserSection: Identifiable {
    let title: String
    let albums: [AlbumInfo]
    var id: String { title }
}

/// A searchable, sortable list for picking an album, shown as a sheet. The
/// first row is a choice that isn't an album, like "New album in my library"
/// or "Don't check".
struct AlbumChooser: View {
    let title: String
    let otherChoice: String
    let sections: [AlbumChooserSection]
    /// The album picked now, or nil when `otherChoice` is picked.
    let selectedID: String?
    let onPick: (AlbumInfo?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @AppStorage(AlbumSortOrder.storageKey) private var sortRaw = AlbumSortOrder.name.rawValue

    var body: some View {
        NavigationStack {
            List {
                if searchText.isEmpty {
                    row(title: otherChoice, subtitle: nil, isSelected: selectedID == nil) {
                        pick(nil)
                    }
                }
                ForEach(filteredSections) { section in
                    Section(section.title) {
                        ForEach(section.albums) { album in
                            row(title: album.title, subtitle: album.itemCount == 1 ? "1 item" : "\(album.itemCount) items",
                                isSelected: album.id == selectedID) {
                                pick(album)
                            }
                        }
                    }
                }
            }
            .overlay {
                if !searchText.isEmpty && filteredSections.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .searchable(text: $searchText, prompt: "Search albums")
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Sort By", selection: $sortRaw) {
                            ForEach(AlbumSortOrder.allCases) { order in
                                Text(order.label).tag(order.rawValue)
                            }
                        }
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private var filteredSections: [AlbumChooserSection] {
        let query = SearchQuery(searchText)
        let order = AlbumSortOrder(saved: sortRaw)
        return sections.compactMap { section in
            let albums = order.sorted(section.albums.filter { query.matches($0.title) }, key: \.sortKey)
            return albums.isEmpty ? nil : AlbumChooserSection(title: section.title, albums: albums)
        }
    }

    private func row(title: String, subtitle: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ album: AlbumInfo?) {
        onPick(album)
        dismiss()
    }
}
