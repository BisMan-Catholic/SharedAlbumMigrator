import Foundation
import MigratorCore
import Photos

/// An album the person can pick as a source or destination.
struct AlbumInfo: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// An iCloud Shared Album (`.albumCloudShared`).
        case shared
        /// A regular album in the person's own library.
        case library
    }

    let id: String
    let title: String
    let itemCount: Int
    let kind: Kind
    /// True when PhotoKit lets this app add items to it. Old-format shared
    /// albums always say no; regular albums say yes.
    let acceptsAppAdds: Bool
    /// True when PhotoKit lets this app delete it (`canPerform(.delete)`).
    /// Photos decides this per album; when it says no, the person deletes the
    /// album in Photos.
    var canDelete = false
    /// When the album's newest and oldest items were taken, for sorting.
    var newestItemDate: Date?
    var oldestItemDate: Date?

    var sortKey: AlbumSortKey {
        AlbumSortKey(title: title, itemCount: itemCount, newestItemDate: newestItemDate, oldestItemDate: oldestItemDate)
    }
}

enum PhotoLibraryError: LocalizedError {
    case notAuthorized
    case albumNotFound
    case albumNotEditable(String)
    case assetNotFound
    case noReadableResource
    case createFailed
    case albumNotDeletable(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized: return "Shared Album Migrator doesn't have full access to Photos."
        case .albumNotFound: return "The album couldn't be found. It may have been deleted."
        case .albumNotEditable(let title): return "Photos doesn't let apps add items to \"\(title)\"."
        case .assetNotFound: return "The item is no longer in the album."
        case .noReadableResource: return "Photos couldn't provide the file for this item."
        case .createFailed: return "Photos couldn't create the album."
        case .albumNotDeletable(let title): return "Photos doesn't let apps delete \"\(title)\". You can delete it in Photos."
        }
    }
}

/// Thin, synchronous-where-possible wrapper around PhotoKit. Every method can
/// be called off the main thread.
struct PhotoLibraryService: Sendable {
    // MARK: Authorization

    static func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: Albums

    /// Every iCloud Shared Album the person owns or subscribes to.
    ///
    /// PhotoKit has no flag that says whether a shared album uses the old or
    /// the new (iOS 27) format, so all of them are listed. `acceptsAppAdds`
    /// is the only behaviour difference an app can observe.
    func sharedAlbums() -> [AlbumInfo] {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil)
        return albums(from: collections, kind: .shared)
    }

    /// Regular albums in the person's library that this app can add to.
    func libraryAlbums() -> [AlbumInfo] {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        return albums(from: collections, kind: .library).filter(\.acceptsAppAdds)
    }

    private func albums(from collections: PHFetchResult<PHAssetCollection>, kind: AlbumInfo.Kind) -> [AlbumInfo] {
        var result: [AlbumInfo] = []
        collections.enumerateObjects { collection, _, _ in
            let count = PHAsset.fetchAssets(in: collection, options: nil).count
            result.append(AlbumInfo(
                id: collection.localIdentifier,
                title: collection.localizedTitle ?? "Untitled album",
                itemCount: count,
                kind: kind,
                acceptsAppAdds: collection.canPerform(.addContent),
                canDelete: collection.canPerform(.delete),
                newestItemDate: count > 0 ? Self.edgeDate(in: collection, newest: true) : nil,
                oldestItemDate: count > 0 ? Self.edgeDate(in: collection, newest: false) : nil
            ))
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// When the album's newest or oldest item was taken, fetching just that one item.
    private static func edgeDate(in collection: PHAssetCollection, newest: Bool) -> Date? {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: !newest)]
        options.fetchLimit = 1
        return PHAsset.fetchAssets(in: collection, options: options).firstObject?.creationDate
    }

    func collection(id: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// A regular album in the person's library, if it still exists.
    func libraryAlbum(id: String) -> AlbumInfo? {
        guard let collection = collection(id: id), collection.assetCollectionSubtype == .albumRegular else { return nil }
        return AlbumInfo(
            id: collection.localIdentifier,
            title: collection.localizedTitle ?? "Untitled album",
            itemCount: PHAsset.fetchAssets(in: collection, options: nil).count,
            kind: .library,
            acceptsAppAdds: collection.canPerform(.addContent),
            canDelete: collection.canPerform(.delete)
        )
    }

    /// Creates a regular album in the person's library.
    func createLibraryAlbum(title: String) async throws -> AlbumInfo {
        let placeholderID = ValueBox<String>()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            placeholderID.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = placeholderID.value, let created = collection(id: id) else {
            throw PhotoLibraryError.createFailed
        }
        return AlbumInfo(id: created.localIdentifier, title: title, itemCount: 0, kind: .library, acceptsAppAdds: true)
    }

    /// Deletes an album. For a shared album this removes it, and its photos,
    /// comments and likes, for everyone who subscribes to it. Photos may ask
    /// the person to confirm; a "Don't Allow" there throws
    /// `PHPhotosError.userCancelled`.
    func deleteAlbum(id: String) async throws {
        guard let collection = collection(id: id) else { throw PhotoLibraryError.albumNotFound }
        guard collection.canPerform(.delete) else {
            throw PhotoLibraryError.albumNotDeletable(collection.localizedTitle ?? "")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.deleteAssetCollections([collection] as NSArray)
        }
    }

    // MARK: Assets

    /// Fingerprints for everything in an album, oldest first.
    func fingerprints(inAlbum id: String) -> [AssetFingerprint] {
        guard let collection = collection(id: id) else { return [] }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let assets = PHAsset.fetchAssets(in: collection, options: options)
        var result: [AssetFingerprint] = []
        result.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            result.append(AssetFingerprint(asset: asset))
        }
        return result
    }

    /// Items in the person's own library (not shared albums) taken within
    /// `window` seconds of `date`.
    func libraryCandidates(near date: Date, window: TimeInterval) -> [AssetFingerprint] {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeiTunesSynced]
        options.includeHiddenAssets = false
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@",
            date.addingTimeInterval(-window) as NSDate,
            date.addingTimeInterval(window) as NSDate
        )
        let assets = PHAsset.fetchAssets(with: options)
        var result: [AssetFingerprint] = []
        assets.enumerateObjects { asset, _, _ in
            result.append(AssetFingerprint(asset: asset))
        }
        return result
    }

    func asset(id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    func assets(ids: [String]) -> [PHAsset] {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var result: [PHAsset] = []
        fetched.enumerateObjects { asset, _, _ in result.append(asset) }
        return result
    }

    /// Adds existing library items to an album in one change.
    func add(assetIDs: [String], toAlbum albumID: String) async throws {
        guard let collection = collection(id: albumID) else { throw PhotoLibraryError.albumNotFound }
        guard collection.canPerform(.addContent) else {
            throw PhotoLibraryError.albumNotEditable(collection.localizedTitle ?? "")
        }
        let assets = self.assets(ids: assetIDs)
        guard !assets.isEmpty else { throw PhotoLibraryError.assetNotFound }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest(for: collection)
            request?.addAssets(assets as NSArray)
        }
    }
}

extension AssetFingerprint {
    init(asset: PHAsset) {
        let kind: MediaKind
        switch asset.mediaType {
        case .image:
            kind = asset.mediaSubtypes.contains(.photoLive) ? .livePhoto : .photo
        case .video:
            kind = .video
        default:
            kind = .other
        }
        self.init(
            id: asset.localIdentifier,
            kind: kind,
            creationDate: asset.creationDate,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.duration,
            latitude: asset.location?.coordinate.latitude,
            longitude: asset.location?.coordinate.longitude,
            isPanorama: asset.mediaSubtypes.contains(.photoPanorama)
        )
    }
}

/// Carries a value out of a PhotoKit change block.
final class ValueBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?

    var value: Value? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
