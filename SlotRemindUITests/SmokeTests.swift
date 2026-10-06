import XCTest

/// The one UI smoke test (docs/app-ios.md §9). Under `-uiTesting` the app talks to `UITestTransport`, so
/// the reviewer login succeeds with any code: login screen → demo login → the four tabs → the week grid shows the
/// fake server's blocks and moves between weeks → the Upcoming list shows its open slot → log out.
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

        // The Week tab is the first one. The fake server hangs its week on the hour the grid opens at, so the
        // blocks are on screen whatever the time of day.
        let blocks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week.block.'"))
        let evaluation = blocks.matching(NSPredicate(format: "label CONTAINS 'Philosophers'")).firstMatch
        XCTAssertTrue(evaluation.waitForExistence(timeout: 10), "the week grid does not show the evaluation block")
        XCTAssertTrue(evaluation.label.hasPrefix("Evaluation, Philosophers, Evaluator, Monday"), evaluation.label)
        XCTAssertTrue(evaluation.label.hasSuffix("conflict"), evaluation.label)
        XCTAssertTrue(evaluation.isHittable, "the evaluation block is not on the first screen of the grid")
        XCTAssertTrue(
            blocks.matching(NSPredicate(format: "label BEGINSWITH 'Open slot'")).firstMatch.exists,
            "the week grid does not show a slot window")

        // The title is the week's range: the arrows and a swipe change it, Today brings it back.
        let thisWeek = app.navigationBars.firstMatch.identifier
        XCTAssertFalse(thisWeek.isEmpty, "the Week tab has no title")
        app.buttons["Next week"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForNonExistence(timeout: 5), "Next week did not move")
        XCTAssertTrue(
            blocks.firstMatch.waitForExistence(timeout: 10), "the next week was not loaded into the grid")
        app.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForExistence(timeout: 5), "Today did not come back")
        app.scrollViews.firstMatch.swipeRight()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForNonExistence(timeout: 5), "a swipe did not move")
        app.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForExistence(timeout: 5), "Today did not come back")
        XCTAssertTrue(evaluation.waitForExistence(timeout: 5), "this week's blocks did not return")

        tabBar.buttons["Upcoming"].tap()
        XCTAssertTrue(
            app.staticTexts["Open slot"].firstMatch.waitForExistence(timeout: 10),
            "the Upcoming list does not show the slot window")
        // The list is lazy and the next Philosophers evaluation can be a week away: scroll to it.
        let evaluationRow = app.staticTexts["Philosophers"].firstMatch
        for _ in 0..<8 where !evaluationRow.exists {
            app.swipeUp()
        }
        XCTAssertTrue(evaluationRow.exists, "the Upcoming list does not show the evaluation")

        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings did not open")
        XCTAssertTrue(
            app.staticTexts["demo"].waitForExistence(timeout: 5), "the account section does not show the login")
        app.buttons["Log out"].tap()
        XCTAssertTrue(app.buttons["Log in with 42"].waitForExistence(timeout: 10), "login screen did not return")
    }
}
