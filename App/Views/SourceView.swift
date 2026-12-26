import MigratorCore
import SwiftUI

/// Step 1: pick the old shared album.
struct SourceView: View {
    @Environment(MigrationModel.self) private var model
    @State private var searchText = ""
    @AppStorage("hideMigratedAlbums") private var hideMigrated = false
    @AppStorage(AlbumSortOrder.storageKey) private var sortRaw = AlbumSortOrder.name.rawValue
    /// The album the person asked to delete, waiting for them to confirm.
    @State private var albumToDelete: AlbumInfo?
    /// An album Photos doesn't let the app delete, so the steps in Photos are shown.
    @State private var albumToDeleteInPhotos: AlbumInfo?
    @Environment(\.openURL) private var openURL
    @State private var albumForNote: AlbumInfo?
    @State private var noteText = ""
    @State private var albumToFinish: AlbumInfo?
    @State private var choosingQueue = false

    private var visibleAlbums: [AlbumInfo] {
        let query = SearchQuery(searchText)
        let matching = model.sharedAlbums.filter { query.matches($0.title) }
        let sorted = AlbumSortOrder(saved: sortRaw).sorted(matching, key: \.sortKey)
        return model.migrated.list.filter(sorted, id: \.id, hidingMigrated: hideMigrated)
    }

    private var hiddenCount: Int {
        guard hideMigrated else { return 0 }
        return model.migrated.list.countMarked(among: model.sharedAlbums.map(\.id))
    }

    var body: some View {
        let parts = model.migrated.list.split(visibleAlbums, id: \.id)
        List {
            if !parts.remaining.isEmpty || parts.migrated.isEmpty {
                Section {
                    ForEach(parts.remaining) { album in
                        albumButton(album)
                    }
                } header: {
                    Text(parts.migrated.isEmpty ? "Shared albums" : "Left to migrate")
                } footer: {
                    if parts.migrated.isEmpty {
                        footer
                    }
                }
            }
            if !parts.migrated.isEmpty {
                Section {
                    ForEach(parts.migrated) { album in
                        albumButton(album)
                    }
                } header: {
                    Text("Migrated")
                } footer: {
                    footer
                }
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
            } else if visibleAlbums.isEmpty && !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else if visibleAlbums.isEmpty {
                ContentUnavailableView(
                    "Every album is migrated",
                    systemImage: "checkmark.circle",
                    description: Text("Turn off Hide Migrated Albums to see them.")
                )
            }
        }
        .confirmationDialog(
            "Delete \"\(albumToDelete?.title ?? "")\"?",
            isPresented: Binding(get: { albumToDelete != nil }, set: { if !$0 { albumToDelete = nil } }),
            titleVisibility: .visible,
            presenting: albumToDelete
        ) { album in
            Button("Delete Shared Album", role: .destructive) {
                Task { await model.deleteSharedAlbum(album) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { album in
            Text(deleteMessage(for: album))
        }
        .alert(
            "Delete \"\(albumToDeleteInPhotos?.title ?? "")\" in Photos",
            isPresented: Binding(get: { albumToDeleteInPhotos != nil }, set: { if !$0 { albumToDeleteInPhotos = nil } }),
            presenting: albumToDeleteInPhotos
        ) { _ in
            Button("Open Photos") { PhotosApp.open(with: openURL) }
            Button("OK", role: .cancel) {}
        } message: { _ in
            Text("Photos doesn't let apps delete this album. \(PhotosApp.deleteSteps)")
        }
        .alert(
            "Note for \"\(albumForNote?.title ?? "")\"",
            isPresented: Binding(get: { albumForNote != nil }, set: { if !$0 { albumForNote = nil } }),
            presenting: albumForNote
        ) { album in
            TextField("Which new shared album it went into", text: $noteText)
            Button("Save") { model.records.setNote(noteText, for: album) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Shown under the album in this list. Leave it empty to remove it.")
        }
        .sheet(item: $albumToFinish) { album in
            NavigationStack {
                FinishView(source: album)
            }
        }
        .sheet(isPresented: $choosingQueue) {
            QueuePickerView()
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
            ToolbarItem(placement: .primaryAction) {
                Button {
                    choosingQueue = true
                } label: {
                    Label("Move Several", systemImage: "square.stack.3d.down.right")
                }
                .disabled(model.sharedAlbums.isEmpty || model.isWorking)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sort By", selection: $sortRaw) {
                        ForEach(AlbumSortOrder.allCases) { order in
                            Text(order.label).tag(order.rawValue)
                        }
                    }
                    Toggle("Hide Migrated Albums", isOn: $hideMigrated)
                } label: {
                    Label("Sort and Filter", systemImage: hideMigrated
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
            }
        }
    }

    private func albumButton(_ album: AlbumInfo) -> some View {
        Button {
            model.selectSource(album)
            model.path.append(.destination)
        } label: {
            AlbumRow(album: album, isMigrated: model.migrated.isMigrated(album.id), record: model.records.record(for: album.id))
        }
        .buttonStyle(.plain)
        .disabled(model.deletingAlbumID == album.id)
        .contextMenu {
            migratedButton(for: album)
            Button {
                noteText = model.records.record(for: album.id)?.note ?? ""
                albumForNote = album
            } label: {
                Label("Edit Note…", systemImage: "note.text")
            }
            if model.records.record(for: album.id)?.stagingAlbumID != nil {
                Button {
                    albumToFinish = album
                } label: {
                    Label("Finish in Photos…", systemImage: "checklist")
                }
            }
            Divider()
            Button(role: .destructive) {
                if album.canDelete {
                    albumToDelete = album
                } else {
                    albumToDeleteInPhotos = album
                }
            } label: {
                Label("Delete Shared Album…", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing) { migratedButton(for: album) }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if hiddenCount > 0 {
                Text(hiddenCount == 1 ? "1 migrated album is hidden." : "\(hiddenCount) migrated albums are hidden.")
            }
            Text("Pick the older album to move from. Photos doesn't tell apps which format an album uses, so every shared album is listed. In Photos, older albums show an Upgrade Shared Album option. Mark an album as migrated with a swipe or a right-click. Touch and hold an album, or right-click it, to add a note, finish it in Photos or delete it.")
        }
    }

    private func deleteMessage(for album: AlbumInfo) -> String {
        var parts: [String] = []
        if !model.migrated.isMigrated(album.id) {
            parts.append("It isn't marked as migrated yet.")
        }
        parts.append("This deletes the album for everyone who subscribes to it, with its photos, videos, comments and likes. Photos and videos saved in your own library stay. This can't be undone.")
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private func migratedButton(for album: AlbumInfo) -> some View {
        if model.migrated.isMigrated(album.id) {
            Button {
                model.migrated.unmark(album.id)
            } label: {
                Label("Mark as Not Migrated", systemImage: "arrow.uturn.backward.circle")
            }
        } else {
            Button {
                model.migrated.mark(album)
            } label: {
                Label("Mark as Migrated", systemImage: "checkmark.circle")
            }
            .tint(.green)
        }
    }
}

struct AlbumRow: View {
    let album: AlbumInfo
    var isMigrated = false
    /// How far moving it got, and the person's note.
    var record: AlbumRecord?

    var body: some View {
        HStack {
            Image(systemName: album.kind == .shared ? "person.2.crop.square.stack" : "rectangle.stack")
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(album.title)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let progress = progressLine {
                    Text(progress)
                        .font(.caption)
                        .foregroundStyle(record?.canResume == true ? Color.orange : Color.secondary)
                }
                if let note = record?.note {
                    Label(note, systemImage: "note.text")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isMigrated {
                Label("Migrated", systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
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

    /// "192 items · Jul 2019", or a range when the photos span several months.
    private var details: String {
        var parts = [album.itemCount == 1 ? "1 item" : "\(album.itemCount) items"]
        if let span = Self.span(from: album.oldestItemDate, to: album.newestItemDate) {
            parts.append(span)
        }
        return parts.joined(separator: " · ")
    }

    /// "212 of 340 moved · 37 at shared size", or "Stopped: …" for a move that
    /// can be picked up again.
    private var progressLine: String? {
        guard let record, let progress = record.progressText else { return nil }
        var parts = [record.canResume && record.moved < record.total ? "Stopped: \(progress)" : progress]
        if record.atSharedSize > 0 { parts.append("\(record.atSharedSize) at shared size") }
        if record.notMoved > 0 { parts.append("\(record.notMoved) not moved") }
        return parts.joined(separator: " · ")
    }

    static func span(from oldest: Date?, to newest: Date?) -> String? {
        guard let oldest, let newest else { return nil }
        let style = Date.FormatStyle().month(.abbreviated).year()
        let start = oldest.formatted(style)
        let end = newest.formatted(style)
        return start == end ? start : "\(start) – \(end)"
    }
}
