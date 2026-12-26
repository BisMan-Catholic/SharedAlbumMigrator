import Photos
import SwiftUI
#if os(iOS)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

/// A small square preview of a Photos item.
struct AssetThumbnail: View {
    let assetID: String
    var side: CGFloat = 56

    @State private var image: PlatformImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            if ScreenshotMode.isActive {
                ScreenshotThumbnail(seed: assetID)
            } else if let image {
                #if os(iOS)
                Image(uiImage: image).resizable().scaledToFill()
                #else
                Image(nsImage: image).resizable().scaledToFill()
                #endif
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: assetID) {
            guard !ScreenshotMode.isActive else { return }
            image = await Self.loadImage(id: assetID, side: side * 2)
        }
    }

    private static func loadImage(id: String, side: CGFloat) async -> PlatformImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        let size = CGSize(width: side, height: side)
        return await withCheckedContinuation { continuation in
            let resumed = ValueBox<Bool>()
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { image, _ in
                // High-quality delivery calls back once; the guard makes sure of it.
                guard resumed.value != true else { return }
                resumed.value = true
                continuation.resume(returning: image)
            }
        }
    }
}

/// A made-up picture for screenshot mode: a soft gradient and a symbol, picked
/// from the item's identifier so each row looks different.
private struct ScreenshotThumbnail: View {
    let seed: String

    private static let symbols = ["sun.max.fill", "mountain.2.fill", "water.waves", "leaf.fill", "sailboat.fill", "tree.fill", "figure.2", "flame.fill"]

    var body: some View {
        // A shared copy and its original share the number at the end, so they match.
        let key = seed.split(separator: "-").last.map(String.init) ?? seed
        let value = key.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let hue = Double(value % 360) / 360
        ZStack {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.55, brightness: 0.95), Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.7)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: Self.symbols[value % Self.symbols.count])
                .font(.title3)
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}
