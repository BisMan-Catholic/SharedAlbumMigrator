import SwiftUI

@main
struct SharedAlbumMigratorApp: App {
    @State private var model = MigrationModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        #if os(macOS)
        .defaultSize(width: 760, height: 640)
        #endif
    }
}
