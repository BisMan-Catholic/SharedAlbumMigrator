import Foundation

/// The kind of media an asset holds, reduced to what matters for matching.
public enum MediaKind: String, Sendable, Codable, CaseIterable {
    case photo
    case livePhoto
    case video
    case other

    /// Whether two kinds can describe the same capture.
    ///
    /// A Live Photo can arrive in an old shared album as a still (for example
    /// when it was shared from a device with Live turned off), so a still and a
    /// Live Photo are treated as compatible.
    public func isCompatible(with other: MediaKind) -> Bool {
        switch (self, other) {
        case (.photo, .photo), (.livePhoto, .livePhoto), (.video, .video):
            return true
        case (.photo, .livePhoto), (.livePhoto, .photo):
            return true
        default:
            return false
        }
    }
}

/// A platform-neutral description of one asset, built from `PHAsset` in the
/// app and from plain values in tests.
public struct AssetFingerprint: Sendable, Hashable, Codable, Identifiable {
    /// The `PHAsset.localIdentifier` in the app.
    public var id: String
    public var kind: MediaKind
    public var creationDate: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Video length in seconds; 0 for stills.
    public var duration: TimeInterval
    public var latitude: Double?
    public var longitude: Double?
    public var isPanorama: Bool

    public init(
        id: String,
        kind: MediaKind,
        creationDate: Date?,
        pixelWidth: Int,
        pixelHeight: Int,
        duration: TimeInterval = 0,
        latitude: Double? = nil,
        longitude: Double? = nil,
        isPanorama: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.creationDate = creationDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.latitude = latitude
        self.longitude = longitude
        self.isPanorama = isPanorama
    }

    /// Long edge in pixels.
    public var longEdge: Int { max(pixelWidth, pixelHeight) }

    /// Width divided by height, or nil when either is unknown.
    public var aspectRatio: Double? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        return Double(pixelWidth) / Double(pixelHeight)
    }

    public var hasLocation: Bool { latitude != nil && longitude != nil }

    /// Distance in meters to another fingerprint's location, if both have one.
    public func distance(to other: AssetFingerprint) -> Double? {
        guard let lat1 = latitude, let lon1 = longitude,
              let lat2 = other.latitude, let lon2 = other.longitude else { return nil }
        return Geo.haversineMeters(lat1: lat1, lon1: lon1, lat2: lat2, lon2: lon2)
    }
}

enum Geo {
    static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let earthRadius = 6_371_000.0
        let toRadians = Double.pi / 180
        let dLat = (lat2 - lat1) * toRadians
        let dLon = (lon2 - lon1) * toRadians
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * toRadians) * cos(lat2 * toRadians) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * atan2(a.squareRoot(), (1 - a).squareRoot())
    }
}
