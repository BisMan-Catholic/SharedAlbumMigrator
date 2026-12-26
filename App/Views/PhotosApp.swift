import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Opens Apple's Photos app, for the steps only Photos can do.
enum PhotosApp {
    @MainActor
    static func open(with openURL: OpenURLAction) {
        #if os(iOS)
        if let url = URL(string: "photos-redirect://") { openURL(url) }
        #else
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        #endif
    }

    /// How to delete a shared album in Photos, for when Photos doesn't let
    /// apps delete it.
    static var deleteSteps: String {
        #if os(iOS)
        "In Photos, open the shared album, tap the People button, then tap Delete Shared Album. If someone else owns the album, you can unsubscribe there instead."
        #else
        "In Photos, Control-click the album under Shared Albums in the sidebar, then choose Delete Shared Album. If someone else owns the album, you can unsubscribe instead."
        #endif
    }
}
