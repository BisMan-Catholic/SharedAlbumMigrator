import XCTest

/// Mac App Store screenshots. Captures the app window; the Screenshots
/// workflow places each one on a 2880×1800 background, a size the Mac App
/// Store accepts.
final class MacScreenshotTests: ScreenshotTestCase {
    @MainActor
    func testMacScreenshots() {
        let albums = launch()
        snap("mac-01-Albums", of: albums, after: albums.staticTexts["Lake Trip 2019"], window: true)
        albums.terminate()

        let review = launch(scene: "plan")
        snap("mac-02-Review", of: review, after: review.staticTexts["Full-resolution originals found"], window: true)
        review.terminate()

        let done = launch(scene: "report")
        snap("mac-03-Done", of: done, after: done.staticTexts["Full-resolution originals"], window: true)
        done.terminate()
    }
}
