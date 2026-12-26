import XCTest

/// iPhone and iPad App Store screenshots. Run by the Screenshots workflow,
/// after each TestFlight upload, on the newest iPhone Pro Max and 13-inch iPad
/// Pro simulators.
final class ScreenshotTests: ScreenshotTestCase {
    /// Runs first (tests run in name order). See `warmUp()`.
    @MainActor
    func test0WarmUp() {
        warmUp()
    }

    @MainActor
    func testAppScreenshots() {
        let albums = launch()
        snap("01-Albums", of: albums, after: albums.staticTexts["Lake Trip 2019"])
        albums.terminate()

        let destination = launch(scene: "destination")
        snap("02-Destination", of: destination, after: destination.navigationBars["Destination"])
        destination.terminate()

        let review = launch(scene: "plan")
        snap("03-Review", of: review, after: review.staticTexts["Full-resolution originals found"])
        review.terminate()

        let done = launch(scene: "report")
        snap("04-Done", of: done, after: done.staticTexts["Full-resolution originals"])
        done.terminate()
    }
}
