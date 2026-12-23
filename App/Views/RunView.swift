import MigratorCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Step 4: progress while moving, then the report and the last step in Photos.
struct RunView: View {
    @Environment(MigrationModel.self) private var model

    var body: some View {
        List {
            if model.isWorking {
                Section {
                    ProgressView(value: model.progress.fraction) {
                        Text(model.progress.message)
                    } currentValueLabel: {
                        Text("\(model.progress.completed) of \(model.progress.total)")
                    }
                } footer: {
                    Text("Keep the app open. Copies from the shared album download one at a time.")
                }
            } else if let report = model.report {
                ReportSections(report: report)
                if let source = model.source {
                    MarkMigratedSection(album: source, report: report)
                }
                if model.destinationNeedsPhotosStep, let destination = model.resolvedDestination {
                    FinishInPhotosSection(albumTitle: destination.title)
                }
            }
        }
        .navigationTitle(model.isWorking ? "Moving" : "Done")
        .navigationBarBackButtonHidden(model.isWorking)
        .toolbar {
            if model.isWorking {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stop") { model.cancelWork() }
                }
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start over") { model.startOver() }
                }
                if let report = model.report {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: report.plainText(), subject: Text("Shared Album Migrator report")) {
                            Label("Share report", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }
}

private struct ReportSections: View {
    let report: MigrationReport

    var body: some View {
        Section {
            LabeledContent("Full-resolution originals", value: "\(report.addedOriginals)")
            if report.addedLibraryItems > 0 {
                LabeledContent("From your library, same size", value: "\(report.addedLibraryItems)")
            }
            LabeledContent("Shared copies", value: "\(report.addedCopies)")
            LabeledContent("Skipped, already there", value: "\(report.skipped)")
            if report.leftOut > 0 {
                LabeledContent("Left out", value: "\(report.leftOut)")
            }
            LabeledContent("Not moved", value: "\(report.failures.count)")
        } header: {
            Text("Added to \(report.destinationTitle)")
        } footer: {
            if report.wasCancelled {
                Text("Stopped before the end. Run it again to pick up where it left off; items already added are skipped.")
            }
        }

        if !report.failures.isEmpty {
            Section("Not moved") {
                ForEach(report.failures) { entry in
                    HStack(spacing: 10) {
                        AssetThumbnail(assetID: entry.sourceID, side: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown date")
                                .font(.subheadline)
                            Text(entry.outcome.label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }

        Section {
            ForEach(MigrationReport.notCarriedOver, id: \.self) { Text($0) }
        } header: {
            Text("Not carried over")
        } footer: {
            Text("Photos doesn't let apps read these from shared albums.")
        }
    }
}

/// Offers to mark the album the move came from as migrated, which moves it to
/// the bottom of the album list.
private struct MarkMigratedSection: View {
    let album: AlbumInfo
    let report: MigrationReport
    @Environment(MigrationModel.self) private var model

    var body: some View {
        Section {
            if model.migrated.isMigrated(album.id) {
                Label("\"\(album.title)\" is marked as migrated", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("Undo") { model.migrated.unmark(album.id) }
            } else {
                Button {
                    model.migrated.mark(albumID: album.id, report: report)
                } label: {
                    Label("Mark \"\(album.title)\" as Migrated", systemImage: "checkmark.circle")
                }
            }
        } footer: {
            Text("Migrated albums move to the bottom of the album list, so you can see what's left. You can change this later with a swipe or a right-click on the album.")
        }
    }
}

/// The last step, which only Photos can do: adding to the new shared album.
private struct FinishInPhotosSection: View {
    let albumTitle: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            #if os(iOS)
            Text("1. In Photos, open the album \"\(albumTitle)\".")
            Text("2. Tap Select, then Select All.")
            Text("3. Tap Share, then Add to Shared Album, and pick your new shared album.")
            Text("4. Tap Post. Photos uploads the originals at full resolution.")
            #else
            Text("1. In Photos, select the album \"\(albumTitle)\" in the sidebar.")
            Text("2. Choose Edit > Select All.")
            Text("3. Click Share, choose Shared Albums, and pick your new shared album.")
            Text("4. Click Post. Photos uploads the originals at full resolution.")
            #endif
            Button("Open Photos") { openPhotos() }
        } header: {
            Text("Last step, in Photos")
        } footer: {
            Text("Once they're in the shared album, you can delete \"\(albumTitle)\" in Photos. Deleting the album doesn't delete the photos.")
        }
    }

    private func openPhotos() {
        #if os(iOS)
        if let url = URL(string: "photos-redirect://") { openURL(url) }
        #else
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        #endif
    }
}
