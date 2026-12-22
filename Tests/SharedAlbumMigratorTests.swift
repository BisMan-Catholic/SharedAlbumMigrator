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
}
