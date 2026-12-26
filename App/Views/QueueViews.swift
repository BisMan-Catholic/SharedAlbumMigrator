import MigratorCore
import SwiftUI

/// Picks several albums to move one after another.
struct QueuePickerView: View {
    @Environment(MigrationModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var searchText = ""
    @AppStorage(AlbumSortOrder.storageKey) private var sortRaw = AlbumSortOrder.name.rawValue

    /// Albums not marked as migrated, in the album list's order.
    private var albums: [AlbumInfo] {
        let query = SearchQuery(searchText)
        let remaining = model.sharedAlbums.filter { !model.migrated.isMigrated($0.id) && query.matches($0.title) }
        return AlbumSortOrder(saved: sortRaw).sorted(remaining, key: \.sortKey)
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                Section {
                    ForEach(albums) { album in
                        Button {
                            if selected.contains(album.id) { selected.remove(album.id) } else { selected.insert(album.id) }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(album.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(album.id) ? Color.accentColor : Color.secondary)
                                AlbumRow(album: album, record: model.records.record(for: album.id))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Albums left to migrate")
                } footer: {
                    Text("Each album goes into its own album in your library, named after it with \"(to share)\", or carries on in the one an unfinished move was using. They use the quality settings from the Destination screen.")
                }

                Section {
                    Toggle("Leave out matches to check", isOn: $model.queueLeavesOutChecks)
                } footer: {
                    Text("Matches to check had more than one possible original, often from a burst. With this on they're left out, so you can move them later after a look. With it off, the best match is used.")
                }
            }
            .searchable(text: $searchText, prompt: "Search albums")
            .navigationTitle("Move Several")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.count == 1 ? "Move 1 Album" : "Move \(selected.count) Albums") {
                        let picked = albums.filter { selected.contains($0.id) }
                        dismiss()
                        model.startQueue(picked)
                        model.path = [.queue]
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }
}

/// Shows each album in the queue as it's moved.
struct QueueView: View {
    @Environment(MigrationModel.self) private var model
    @State private var albumToFinish: AlbumInfo?

    var body: some View {
        List {
            if model.isQueueRunning {
                Section {
                    ProgressView(value: model.progress.fraction) {
                        Text(model.progress.message)
                    } currentValueLabel: {
                        if model.progress.total > 0 {
                            Text("\(model.progress.completed) of \(model.progress.total)")
                        }
                    }
                } header: {
                    Text(currentTitle)
                } footer: {
                    Text("Keep the app open. Copies from shared albums download one at a time.")
                }
            }

            Section("Albums") {
                ForEach(model.queue) { entry in
                    QueueRow(entry: entry)
                        .contextMenu {
                            if case .done = entry.status, model.records.record(for: entry.id)?.stagingAlbumID != nil {
                                Button("Finish in Photos…") { albumToFinish = entry.album }
                            }
                        }
                }
            }

            if !model.isQueueRunning && model.queue.contains(where: { if case .done = $0.status { return true } else { return false } }) {
                Section {
                    Text("Each album's items are in your library, in an album named after it with \"(to share)\". Add each one to its new shared album in Photos with Share > Add to Shared Album.")
                    ForEach(model.queue.filter { if case .done = $0.status { return true } else { return false } }) { entry in
                        Button("Finish \"\(entry.album.title)\"…") { albumToFinish = entry.album }
                    }
                } header: {
                    Text("Last step, in Photos")
                }
            }
        }
        .sheet(item: $albumToFinish) { album in
            NavigationStack {
                FinishView(source: album)
            }
        }
        .navigationTitle(model.isQueueRunning ? "Moving" : "Done")
        .navigationBarBackButtonHidden(model.isQueueRunning)
        .toolbar {
            if model.isQueueRunning {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stop") { model.cancelWork() }
                }
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.startOver() }
                }
            }
        }
    }

    private var currentTitle: String {
        let current = model.queue.first { $0.status == .scanning || $0.status == .moving }
        return current.map { "Now: \($0.album.title)" } ?? "Working"
    }
}

private struct QueueRow: View {
    let entry: QueueEntry

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.album.title)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch entry.status {
        case .waiting: Image(systemName: "clock").foregroundStyle(.secondary)
        case .scanning, .moving: ProgressView().controlSize(.small)
        case .done(let report):
            if report.failures.isEmpty {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            }
        case .stopped: Image(systemName: "pause.circle").foregroundStyle(.secondary)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }

    private var status: String {
        switch entry.status {
        case .waiting: return "Waiting"
        case .scanning: return "Looking for originals…"
        case .moving: return "Moving…"
        case .done(let report):
            var parts = ["\(report.addedOriginals + report.addedLibraryItems + report.addedCopies) moved"]
            if report.addedCopies > 0 { parts.append("\(report.addedCopies) at shared size") }
            if report.skipped > 0 { parts.append("\(report.skipped) already there") }
            if report.leftOut > 0 { parts.append("\(report.leftOut) left out") }
            if !report.failures.isEmpty { parts.append("\(report.failures.count) not moved") }
            return parts.joined(separator: " · ")
        case .stopped: return "Stopped. Moving it again picks up where it left off."
        case .failed(let message): return message
        }
    }
}
