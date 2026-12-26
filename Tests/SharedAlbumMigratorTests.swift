import Foundation
import MigratorCore
import Testing
@testable import SharedAlbumMigrator

@Suite("App layer")
struct SharedAlbumMigratorTests {
    @Test func filenamesWithSlashesAreMadeSafe() {
        #expect(AssetCopier.safeFilename("2019/IMG_0001.HEIC", fallback: "item") == "2019_IMG_0001.HEIC")
    }

    @Test func emptyFilenameFallsBack() {
        #expect(AssetCopier.safeFilename("  ", fallback: "item") == "item")
    }

    @MainActor
    @Test func newLibraryAlbumFinishesInPhotos() {
        let model = MigrationModel()
        #expect(model.destinationChoice == .newLibraryAlbum)
        #expect(model.destinationNeedsPhotosStep)
    }

    @MainActor
    @Test func writableSharedAlbumGoesStraightIn() {
        let model = MigrationModel()
        let album = AlbumInfo(id: "a", title: "Family", itemCount: 3, kind: .shared, acceptsAppAdds: true)
        model.destinationChoice = .existing(album)
        #expect(!model.destinationNeedsPhotosStep)
    }

    @MainActor
    @Test func choosingSourceSuggestsAlbumName() {
        let model = MigrationModel()
        let album = AlbumInfo(id: "s", title: "Lake Trip", itemCount: 10, kind: .shared, acceptsAppAdds: false)
        model.selectSource(album)
        #expect(model.newAlbumTitle == "Lake Trip (to share)")
    }

    @MainActor
    @Test func migratedAlbumsAreSavedAndRestored() throws {
        let suite = "SharedAlbumMigratorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let album = AlbumInfo(id: "s", title: "Lake Trip", itemCount: 10, kind: .shared, acceptsAppAdds: false)
        let store = MigratedAlbumStore(defaults: defaults)
        store.mark(album)
        #expect(store.isMigrated("s"))

        let reopened = MigratedAlbumStore(defaults: defaults)
        #expect(reopened.isMigrated("s"))
        #expect(reopened.record(for: "s")?.title == "Lake Trip")

        reopened.unmark("s")
        #expect(!MigratedAlbumStore(defaults: defaults).isMigrated("s"))
        #expect(defaults.data(forKey: MigratedAlbumStore.defaultsKey) == nil)
    }

    @MainActor
    @Test func finishedMoveIntoLibraryMarksTheAlbum() throws {
        let suite = "SharedAlbumMigratorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = MigrationModel(defaults: defaults)
        #expect(model.autoMarkMigrated)
        let source = AlbumInfo(id: "s", title: "Lake Trip", itemCount: 1, kind: .shared, acceptsAppAdds: false)
        let destination = AlbumInfo(id: "d", title: "Lake Trip (to share)", itemCount: 0, kind: .library, acceptsAppAdds: true)
        let entry = ReportEntry(sourceID: "p1", kind: .photo, creationDate: nil, outcome: .addedOriginal)
        let report = MigrationReport(sourceAlbumTitle: source.title, destinationTitle: destination.title, entries: [entry])

        model.applyAutoMark(source: source, destination: destination, report: report)
        #expect(model.lastAutoMark == .mark)
        #expect(model.migrated.isMigrated("s"))
        #expect(model.migrated.record(for: "s")?.itemsMoved == 1)
    }

    @MainActor
    @Test func autoMarkCanBeTurnedOffAndIsRemembered() throws {
        let suite = "SharedAlbumMigratorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = MigrationModel(defaults: defaults)
        model.setAutoMarkMigrated(false)
        #expect(!MigrationModel(defaults: defaults).autoMarkMigrated)

        let source = AlbumInfo(id: "s", title: "Lake Trip", itemCount: 1, kind: .shared, acceptsAppAdds: false)
        let destination = AlbumInfo(id: "d", title: "Lake Trip (to share)", itemCount: 0, kind: .library, acceptsAppAdds: true)
        let entry = ReportEntry(sourceID: "p1", kind: .photo, creationDate: nil, outcome: .addedOriginal)
        let report = MigrationReport(sourceAlbumTitle: source.title, destinationTitle: destination.title, entries: [entry])
        model.applyAutoMark(source: source, destination: destination, report: report)
        #expect(model.lastAutoMark == .turnedOff)
        #expect(!model.migrated.isMigrated("s"))
    }

    @MainActor
    @Test func anUnfinishedMoveIsPickedUpAgain() throws {
        let suite = "SharedAlbumMigratorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let source = AlbumInfo(id: "s", title: "Lake Trip", itemCount: 3, kind: .shared, acceptsAppAdds: false)
        let staging = AlbumInfo(id: "lib", title: "Lake Trip (to share)", itemCount: 1, kind: .library, acceptsAppAdds: true)
        let model = MigrationModel(defaults: defaults)
        model.libraryAlbums = [staging]
        model.records.startRun(source: source, staging: staging, total: 3)

        // Opened again later: the store is read back, and the move carries on in the same album.
        let reopened = MigrationModel(defaults: defaults)
        reopened.libraryAlbums = [staging]
        reopened.selectSource(source)
        #expect(reopened.destinationChoice == .existing(staging))
        #expect(reopened.records.record(for: "s")?.state == .running)
    }

    @MainActor
    @Test func aFinishedMoveStartsANewAlbumNextTime() throws {
        let suite = "SharedAlbumMigratorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let source = AlbumInfo(id: "s", title: "Lake Trip", itemCount: 1, kind: .shared, acceptsAppAdds: false)
        let staging = AlbumInfo(id: "lib", title: "Lake Trip (to share)", itemCount: 1, kind: .library, acceptsAppAdds: true)
        let model = MigrationModel(defaults: defaults)
        model.libraryAlbums = [staging]
        let entry = ReportEntry(sourceID: "p1", kind: .photo, creationDate: nil, outcome: .addedOriginal)
        let report = MigrationReport(sourceAlbumTitle: source.title, destinationTitle: staging.title, entries: [entry])
        model.duplicateCheckAlbum = AlbumInfo(id: "new", title: "Family 2027", itemCount: 0, kind: .shared, acceptsAppAdds: false)
        model.recordFinishedRun(source: source, destination: staging, report: report)
        #expect(model.records.record(for: "s")?.note == "Going into Family 2027")

        model.duplicateCheckAlbum = nil
        model.selectSource(source)
        #expect(model.destinationChoice == .newLibraryAlbum)
    }
}
