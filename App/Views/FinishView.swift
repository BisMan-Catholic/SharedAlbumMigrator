import MigratorCore
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Helps with the last step in Photos for one album: how to add the gathered
/// items to the new shared album, a check that they're all there, and
/// deleting the library album afterwards.
struct FinishView: View {
    let source: AlbumInfo

    @Environment(MigrationModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var choosingSharedAlbum = false
    @State private var checkedAlbum: AlbumInfo?
    @State private var result: FinishCheck.Result?
    @State private var isChecking = false
    @State private var confirmingDelete = false
    @State private var copied = false

    private var record: AlbumRecord? { model.records.record(for: source.id) }
    private var stagingTitle: String { record?.stagingAlbumTitle ?? "\(source.title) (to share)" }

    var body: some View {
        Form {
            Section {
                #if os(iOS)
                Text("1. In Photos, open the album \"\(stagingTitle)\".")
                Text("2. Tap Select, then Select All.")
                Text("3. Tap Share, then Add to Shared Album. Pick your new shared album, or choose New Shared Album to make one now.")
                Text("4. Tap Post. Photos uploads the originals at full resolution.")
                #else
                Text("1. In Photos, select the album \"\(stagingTitle)\" in the sidebar.")
                Text("2. Choose Edit > Select All.")
                Text("3. Click Share, choose Shared Albums, and pick your new shared album, or choose New Shared Album to make one now.")
                Text("4. Click Post. Photos uploads the originals at full resolution.")
                #endif
                Button("Open Photos") { PhotosApp.open(with: openURL) }
                Button(copied ? "Copied" : "Copy Album Name") {
                    copyToClipboard(stagingTitle)
                    copied = true
                }
            } header: {
                Text("Add them to the shared album")
            } footer: {
                Text("Photos doesn't let apps open a particular album, create shared albums or add to them, so this step happens in Photos. Paste the album name into Photos' search to find it.")
            }

            Section {
                Button {
                    choosingSharedAlbum = true
                } label: {
                    LabeledContent("New shared album") {
                        Text(checkedAlbum?.title ?? "Choose…")
                    }
                }
                if isChecking {
                    ProgressView("Comparing…")
                } else if let result {
                    resultText(result)
                }
            } header: {
                Text("Check")
            } footer: {
                Text("Compares the items in \"\(stagingTitle)\" with the shared album by capture time and shape. Shared albums can take a while to upload, so check again later if some aren't there yet.")
            }

            Section {
                Button("Delete \"\(stagingTitle)\"", role: .destructive) {
                    confirmingDelete = true
                }
                .disabled(record?.stagingAlbumID == nil)
            } header: {
                Text("Clean up")
            } footer: {
                Text("Deletes only the album in your library. The photos and videos stay in your library and in the shared album.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Finish \(source.title)")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(isPresented: $choosingSharedAlbum) {
            AlbumChooser(
                title: "New shared album",
                otherChoice: "None",
                sections: [AlbumChooserSection(title: "Shared albums", albums: model.sharedAlbums.filter { $0.id != source.id })],
                selectedID: checkedAlbum?.id
            ) { album in
                checkedAlbum = album
                result = nil
                if let album { check(album) }
            }
        }
        .confirmationDialog("Delete \"\(stagingTitle)\"?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Album", role: .destructive) {
                Task {
                    if await model.deleteStagingAlbum(for: source) { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteMessage)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private var deleteMessage: String {
        var message = "The photos and videos stay in your library."
        if let result, !result.allThere {
            message = "\(result.missing.count) items aren't in the shared album yet. " + message
        } else if result == nil {
            message = "You haven't checked the shared album yet. " + message
        }
        return message
    }

    @ViewBuilder
    private func resultText(_ result: FinishCheck.Result) -> some View {
        if result.allThere {
            Label(result.checked == 1 ? "The item is in the shared album." : "All \(result.checked) items are in the shared album.",
                  systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Label(result.missing.count == 1 ? "1 item isn't in the shared album yet." : "\(result.missing.count) items aren't in the shared album yet.",
                  systemImage: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
        }
        if result.unchecked > 0 {
            Text(result.unchecked == 1 ? "1 item has no capture date, so it couldn't be checked." : "\(result.unchecked) items have no capture date, so they couldn't be checked.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func check(_ album: AlbumInfo) {
        guard let stagingID = record?.stagingAlbumID else { return }
        isChecking = true
        Task {
            result = await model.checkFinished(stagingAlbumID: stagingID, sharedAlbumID: album.id)
            isChecking = false
            if record?.note == nil {
                model.records.setNote("Went into \(album.title)", for: source)
            }
        }
    }

    private func copyToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
