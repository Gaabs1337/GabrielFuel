import XCTest

/// End-to-end UI tests that drive the real app in the Simulator and capture
/// screenshots as attachments. The DEBUG DummyDataSeeder seeds ~90 days of data
/// on first launch, so the app lands on Home (onboarding skipped) with content.
final class GabrielFuelUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func test_launch_lands_on_home() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 20),
                      "App did not reach the Home screen")
        shot(app, "01_Home")
    }
}
