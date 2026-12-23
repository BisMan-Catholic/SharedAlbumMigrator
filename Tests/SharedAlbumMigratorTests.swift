import Foundation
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
}
