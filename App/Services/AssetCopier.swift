import AVFoundation
import Foundation
import Photos
import UniformTypeIdentifiers

/// Copies one item from a shared album into the person's library, keeping its
/// capture date and location, and adds it to an album in the same change.
///
/// Old-format shared albums only hold reduced copies (2048 px photos, 720p
/// video), so this is the fallback when no original is found in the library.
struct AssetCopier: Sendable {
    private let library = PhotoLibraryService()

    /// Exported files for one asset, waiting to be imported.
    private struct ExportedFiles {
        var primary: URL
        var primaryType: PHAssetResourceType
        var pairedVideo: URL?
        var filename: String?
        var directory: URL
    }

    func copy(sharedAssetID: String, intoAlbum albumID: String) async throws {
        guard let asset = library.asset(id: sharedAssetID) else { throw PhotoLibraryError.assetNotFound }
        guard let album = library.collection(id: albumID) else { throw PhotoLibraryError.albumNotFound }
        guard album.canPerform(.addContent) else {
            throw PhotoLibraryError.albumNotEditable(album.localizedTitle ?? "")
        }

        let files = try await export(asset)
        defer { try? FileManager.default.removeItem(at: files.directory) }

        let creationDate = asset.creationDate
        let location = asset.location
        let isFavorite = asset.isFavorite

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let primaryOptions = PHAssetResourceCreationOptions()
            primaryOptions.shouldMoveFile = true
            primaryOptions.originalFilename = files.filename
            request.addResource(with: files.primaryType, fileURL: files.primary, options: primaryOptions)

            if let paired = files.pairedVideo {
                let pairedOptions = PHAssetResourceCreationOptions()
                pairedOptions.shouldMoveFile = true
                request.addResource(with: .pairedVideo, fileURL: paired, options: pairedOptions)
            }

            request.creationDate = creationDate
            request.location = location
            request.isFavorite = isFavorite

            if let placeholder = request.placeholderForCreatedAsset,
               let albumRequest = PHAssetCollectionChangeRequest(for: album) {
                albumRequest.addAssets([placeholder] as NSArray)
            }
        }
    }

    // MARK: Export

    private func export(_ asset: PHAsset) async throws -> ExportedFiles {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedAlbumMigrator", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        do {
            if let files = try await exportResources(of: asset, to: directory) {
                return files
            }
            return try await exportRendered(asset, to: directory)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    /// Preferred path: write the asset's own resources, which keeps Live Photos paired.
    private func exportResources(of asset: PHAsset, to directory: URL) async throws -> ExportedFiles? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard !resources.isEmpty else { return nil }

        func first(_ types: [PHAssetResourceType]) -> PHAssetResource? {
            for type in types {
                if let match = resources.first(where: { $0.type == type }) { return match }
            }
            return nil
        }

        let primary: PHAssetResource?
        let primaryType: PHAssetResourceType
        switch asset.mediaType {
        case .image:
            primary = first([.fullSizePhoto, .photo])
            primaryType = .photo
        case .video:
            primary = first([.fullSizeVideo, .video])
            primaryType = .video
        default:
            return nil
        }
        guard let primary else { return nil }

        do {
            let primaryURL = directory.appendingPathComponent(Self.safeFilename(primary.originalFilename, fallback: "item"))
            try await write(primary, to: primaryURL)

            var pairedURL: URL?
            if asset.mediaSubtypes.contains(.photoLive), let paired = first([.fullSizePairedVideo, .pairedVideo]) {
                let url = directory.appendingPathComponent(Self.safeFilename(paired.originalFilename, fallback: "paired.mov"))
                do {
                    try await write(paired, to: url)
                    pairedURL = url
                } catch {
                    // Keep the still if the motion part can't be read.
                    pairedURL = nil
                }
            }
            return ExportedFiles(primary: primaryURL, primaryType: primaryType, pairedVideo: pairedURL,
                                 filename: primary.originalFilename, directory: directory)
        } catch {
            // Fall back to the rendered version below.
            return nil
        }
    }

    private func write(_ resource: PHAssetResource, to url: URL) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// Fallback: ask Photos for the image data or the video file.
    private func exportRendered(_ asset: PHAsset, to directory: URL) async throws -> ExportedFiles {
        switch asset.mediaType {
        case .image:
            let (data, typeIdentifier) = try await imageData(for: asset)
            let ext = typeIdentifier.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg"
            let url = directory.appendingPathComponent("photo.\(ext)")
            try data.write(to: url)
            return ExportedFiles(primary: url, primaryType: .photo, pairedVideo: nil, filename: nil, directory: directory)
        case .video:
            let source = try await videoURL(for: asset)
            let url = directory.appendingPathComponent(source.lastPathComponent.isEmpty ? "video.mov" : source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: url)
            return ExportedFiles(primary: url, primaryType: .video, pairedVideo: nil, filename: nil, directory: directory)
        default:
            throw PhotoLibraryError.noReadableResource
        }
    }

    private func imageData(for asset: PHAsset) async throws -> (Data, String?) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, typeIdentifier, _, info in
                if let data {
                    continuation.resume(returning: (data, typeIdentifier))
                } else {
                    let error = info?[PHImageErrorKey] as? Error ?? PhotoLibraryError.noReadableResource
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func videoURL(for asset: PHAsset) async throws -> URL {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
                if let urlAsset = avAsset as? AVURLAsset {
                    continuation.resume(returning: urlAsset.url)
                } else {
                    let error = info?[PHImageErrorKey] as? Error ?? PhotoLibraryError.noReadableResource
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    static func safeFilename(_ name: String, fallback: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }
}
