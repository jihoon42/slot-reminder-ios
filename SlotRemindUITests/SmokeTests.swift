import XCTest

/// The one UI smoke test (docs/app-ios.md §9). Under `-uiTesting` the app talks to `UITestTransport`, so
/// the reviewer login succeeds with any code: login screen → demo login → the four tabs → the Upcoming list
/// shows the fake server's open slot → log out.
final class SmokeTests: XCTestCase {
    @MainActor
    func testReviewerLoginShowsTheFourTabsAndLogsOut() {
        let app = XCUIApplication()
        // Labels are looked up in English regardless of the simulator's language.
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.buttons["Log in with 42"].waitForExistence(timeout: 10), "login screen did not appear")
        app.buttons["Reviewer login"].tap()

        let field = app.textFields["reviewerAccessCode"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "reviewer login sheet did not open")
        field.tap()
        field.typeText("review-code")
        app.buttons["Log in"].tap()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "tab bar did not appear after the reviewer login")
        for title in ["Week", "Upcoming", "Timetable", "Settings"] {
            XCTAssertTrue(tabBar.buttons[title].exists, "missing tab: \(title)")
        }

        tabBar.buttons["Upcoming"].tap()
        XCTAssertTrue(
            app.staticTexts["Open slot"].waitForExistence(timeout: 10),
            "the Upcoming list does not show the slot window")
        XCTAssertTrue(app.staticTexts["Philosophers"].exists, "the Upcoming list does not show the evaluation")

        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings did not open")
        XCTAssertTrue(
            app.staticTexts["demo"].waitForExistence(timeout: 5), "the account section does not show the login")
        app.buttons["Log out"].tap()
        XCTAssertTrue(app.buttons["Log in with 42"].waitForExistence(timeout: 10), "login screen did not return")
    }
}
