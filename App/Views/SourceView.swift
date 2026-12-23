import MigratorCore
import SwiftUI

/// Step 1: pick the old shared album.
struct SourceView: View {
    @Environment(MigrationModel.self) private var model
    @State private var searchText = ""

    private var visibleAlbums: [AlbumInfo] {
        let query = SearchQuery(searchText)
        return model.sharedAlbums.filter { query.matches($0.title) }
    }

    var body: some View {
        List {
            Section {
                ForEach(visibleAlbums) { album in
                    Button {
                        model.selectSource(album)
                        model.path.append(.destination)
                    } label: {
                        AlbumRow(album: album)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Shared albums")
            } footer: {
                Text("Pick the older album to move from. Photos doesn't tell apps which format an album uses, so every shared album is listed. In Photos, older albums show an Upgrade Shared Album option.")
            }
        }
        .overlay {
            if model.isLoadingAlbums && model.sharedAlbums.isEmpty {
                ProgressView("Loading albums…")
            } else if model.sharedAlbums.isEmpty {
                ContentUnavailableView(
                    "No shared albums",
                    systemImage: "rectangle.stack.badge.person.crop",
                    description: Text("Turn on Shared Albums in iCloud settings for Photos, then come back.")
                )
            } else if visibleAlbums.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .searchable(text: $searchText, prompt: "Search albums")
        .navigationTitle("Choose an album")
        .refreshable { await model.loadAlbums() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await model.loadAlbums() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
    }
}

struct AlbumRow: View {
    let album: AlbumInfo

    var body: some View {
        HStack {
            Image(systemName: album.kind == .shared ? "person.2.crop.square.stack" : "rectangle.stack")
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(album.title)
                Text(album.itemCount == 1 ? "1 item" : "\(album.itemCount) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if album.kind == .shared && album.acceptsAppAdds {
                Text("Apps can add")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.tint.opacity(0.15), in: Capsule())
            }
        }
        .contentShape(Rectangle())
    }
}
