import Photos
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct AccessView: View {
    @Environment(MigrationModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Move a shared album", systemImage: "photo.stack")
        } description: {
            VStack(spacing: 12) {
                Text("Shared Album Migrator moves the photos and videos from an older shared album into one that uses the new full-resolution format.")
                Text("Where your own library has the original of a shared photo, it uses that original instead of the reduced shared copy.")
                if model.authorization == .limited {
                    Text("Shared albums aren't visible with limited access, so it needs full access to your photos.")
                        .foregroundStyle(.secondary)
                }
            }
        } actions: {
            switch model.authorization {
            case .notDetermined:
                Button("Allow access to Photos") {
                    Task { await model.requestAccess() }
                }
                .buttonStyle(.borderedProminent)
            default:
                Button("Open Settings") { openSettings() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .navigationTitle("Shared Album Migrator")
    }

    private func openSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") { openURL(url) }
        #endif
    }
}
