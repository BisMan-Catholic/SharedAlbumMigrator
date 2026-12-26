import XCTest

/// Shared helpers for the App Store screenshot tests. Attachment names become
/// file names (see scripts/collect_screenshots.py in BisMan-Catholic/.github).
class ScreenshotTestCase: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    /// Launches the app in screenshot mode (App/ScreenshotMode.swift), with
    /// made-up albums and photos, at `scene` (destination, plan or report) or
    /// at the album list.
    @MainActor
    func launch(scene: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshots"] + (scene.map { ["-screenshotScene", $0] } ?? [])
        #if os(macOS)
        // Don't restore windows from the run before. A relaunch after app.terminate()
        // can otherwise come up with no window at all.
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
        app.launch()
        #if os(macOS)
        if !app.windows.firstMatch.waitForExistence(timeout: 10) {
            app.activate()
            app.typeKey("n", modifierFlags: .command) // File > New Window
            _ = app.windows.firstMatch.waitForExistence(timeout: 10)
        }
        #endif
        return app
    }

    /// Launches once without taking anything, for a test named `test0WarmUp`
    /// (tests run in name order). The first launch on a fresh simulator can be
    /// slow, so a problem here doesn't fail the run.
    @MainActor
    func warmUp(seconds: TimeInterval = 15) {
        XCTExpectFailure("The first launch on a fresh simulator can be slow", strict: false)
        let app = launch()
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
        app.terminate()
    }

    @MainActor
    func snap(_ name: String, of app: XCUIApplication, after element: XCUIElement? = nil, window: Bool = false) {
        if let element { _ = element.waitForExistence(timeout: 8) }
        sleep(1) // let animations settle
        let screenshot = window ? app.windows.firstMatch.screenshot() : XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
