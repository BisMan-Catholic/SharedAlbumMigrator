import MigratorCore
import SwiftUI

/// Step 2: where the items go, what to skip, and how to match originals.
struct DestinationView: View {
    @Environment(MigrationModel.self) private var model
    @State private var choosingDestination = false
    @State private var choosingDuplicateCheck = false

    var body: some View {
        @Bindable var model = model
        Form {
            if let source = model.source {
                Section {
                    AlbumRow(album: source, record: model.records.record(for: source.id))
                } header: {
                    Text("Moving from")
                } footer: {
                    if let staging = model.resumableStagingAlbum(for: source), model.destinationChoice == .existing(staging) {
                        Text("This picks up where the last move stopped, in \"\(staging.title)\". Items already there are skipped.")
                    }
                }
            }

            Section {
                Button {
                    choosingDestination = true
                } label: {
                    LabeledContent("Destination") {
                        Text(destinationTitle)
                    }
                }
                if model.destinationChoice == .newLibraryAlbum {
                    TextField("Album name", text: $model.newAlbumTitle)
                }
            } header: {
                Text("Put the photos in")
            } footer: {
                if model.destinationNeedsPhotosStep {
                    Text("Photos doesn't let apps create shared albums or add to them. The app gathers everything, at the best quality it can find, in an album in your library. Then you add that album's items to your new shared album in Photos with Share > Add to Shared Album, which uploads them at full resolution.")
                } else {
                    Text("Items go straight into this shared album.")
                }
            }

            if model.destinationNeedsPhotosStep {
                Section {
                    Toggle("Mark album as migrated when done", isOn: Binding(
                        get: { model.autoMarkMigrated },
                        set: { model.setAutoMarkMigrated($0) }
                    ))
                } footer: {
                    Text("When every item makes it into the album in your library, the shared album is marked as migrated and moves to the bottom of the album list.")
                }
            }

            Section {
                Button {
                    choosingDuplicateCheck = true
                } label: {
                    LabeledContent("Check for duplicates in") {
                        Text(model.duplicateCheckAlbum?.title ?? "Don't check")
                    }
                }
            } header: {
                Text("New shared album")
            } footer: {
                Text("Pick the new shared album here so photos that are already in it are skipped. If you haven't made it yet, you can make it at the last step, in Photos, with Share > Add to Shared Album > New Shared Album.")
            }

            Section {
                Toggle("Use originals from my library", isOn: $model.options.preferOriginals)
                Toggle("Allow wider date matching", isOn: $model.useRelaxedDates)
                    .disabled(!model.options.preferOriginals)
                Toggle("Copy items I don't have the original of", isOn: $model.options.copyWhenNoOriginal)
                Toggle("Include videos", isOn: $model.options.includeVideos)
            } header: {
                Text("Quality")
            } footer: {
                Text("Old shared albums only hold reduced copies: photos up to 2048 pixels and videos up to 720p. Photos that are also in your own library, such as ones you took or saved, can be matched to their full-resolution originals. Items other people added can only be copied at the shared size. Wider date matching helps when dates were edited or photos were imported, and finds more possible matches to review.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $choosingDestination) {
            AlbumChooser(
                title: "Put the photos in",
                otherChoice: "New album in my library",
                sections: destinationSections,
                selectedID: selectedDestinationID
            ) { album in
                model.destinationChoice = album.map { .existing($0) } ?? .newLibraryAlbum
            }
        }
        .sheet(isPresented: $choosingDuplicateCheck) {
            AlbumChooser(
                title: "Check for duplicates in",
                otherChoice: "Don't check",
                sections: [AlbumChooserSection(title: "Shared albums", albums: model.sharedAlbums.filter { $0.id != model.source?.id })],
                selectedID: model.duplicateCheckAlbum?.id
            ) { album in
                model.duplicateCheckAlbum = album
            }
        }
        .navigationTitle("Destination")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Scan") {
                    model.scan()
                    model.path.append(.plan)
                }
                .disabled(model.source == nil || (model.destinationChoice == .newLibraryAlbum && model.newAlbumTitle.trimmingCharacters(in: .whitespaces).isEmpty))
            }
        }
    }

    private var destinationTitle: String {
        switch model.destinationChoice {
        case .newLibraryAlbum: return "New album in my library"
        case .existing(let album): return album.title
        }
    }

    private var selectedDestinationID: String? {
        if case .existing(let album) = model.destinationChoice { return album.id }
        return nil
    }

    private var destinationSections: [AlbumChooserSection] {
        var sections = [AlbumChooserSection(title: "My albums", albums: model.libraryAlbums)]
        let shared = model.writableSharedAlbums.filter { $0.id != model.source?.id }
        if !shared.isEmpty {
            sections.append(AlbumChooserSection(title: "Shared albums that accept apps", albums: shared))
        }
        return sections.filter { !$0.albums.isEmpty }
    }
}
