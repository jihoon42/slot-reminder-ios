import XCTest

/// The one UI smoke test (docs/app-ios.md §9). Step 1: the app launches and shows the four tabs.
/// Step 2 extends it to the login screen and the demo login with a fake transport.
final class SmokeTests: XCTestCase {
    @MainActor
    func testLaunchShowsTheFourTabs() {
        let app = XCUIApplication()
        // Tab titles are looked up in English regardless of the simulator's language.
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "tab bar did not appear")
        for title in ["Week", "Upcoming", "Timetable", "Settings"] {
            XCTAssertTrue(tabBar.buttons[title].exists, "missing tab: \(title)")
        }

        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings did not open")
        XCTAssertTrue(app.staticTexts["Version"].waitForExistence(timeout: 5), "About section is missing")
    }
}
