import XCTest

/// The one UI smoke test (docs/app-ios.md §9). Under `-uiTesting` the app talks to `UITestTransport`, so
/// the reviewer login succeeds with any code: login screen → demo login → the five tabs → the Home tab shows this
/// month's logtime with a baseline row and the exams, an exam row opens its sheet (1.1) → the week grid shows the
/// fake server's blocks, a block opens its detail sheet, the grid moves between weeks → the Upcoming list shows its
/// open slot → the Timetable tab lists the sample set, a class is added to it and the grid shows the class → a long
/// press on an empty spot of the grid adds an event, the grid shows it and its Upcoming row opens the detail sheet
/// → Settings: a notification switch is turned off, a feed is made and its URL screen closed, the feed is listed →
/// the Week tab's bell opens the notification history with its rows → the account section offers Delete account on
/// the demo account too and the About section links to the privacy policy and support pages → log out. Then the
/// app is started as a tapped
/// notification would start it (`-uiTestOpenPush`): an evaluation reminder opens the evaluation's sheet, a slot
/// reminder the window's, an exam reminder the exam's on the Home tab.
final class SmokeTests: XCTestCase {
    @MainActor
    func testReviewerLoginShowsTheFiveTabsAndLogsOut() {
        let app = XCUIApplication()
        // Labels are looked up in English regardless of the simulator's language. The one-time offer to turn
        // notifications on is asked for: it comes up once the first agenda is in and is answered "Not now".
        let languageArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += ["-uiTesting", "-uiTestPushPrompt"] + languageArguments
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
        for title in ["Home", "Week", "Upcoming", "Timetable", "Settings"] {
            XCTAssertTrue(tabBar.buttons[title].exists, "missing tab: \(title)")
        }

        // The offer to turn notifications on, over the tabs, once the agenda is in: "Not now" puts it away.
        let notNow = app.buttons["push.prompt.notNow"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 10), "the notification permission sheet did not come up")
        XCTAssertTrue(app.buttons["push.prompt.turnOn"].exists, "the permission sheet has no Turn on button")
        attachScreenshot(named: "push-permission", whenStill: notNow)
        notNow.tap()
        XCTAssertTrue(notNow.waitForNonExistence(timeout: 5), "Not now did not close the permission sheet")

        // The Home tab is the first one (1.1): this month's logtime — the counted time, a row per baseline — and
        // the exams, whose first row is the next Friday's exam of the fake server; it opens the exam's sheet with
        // the Friday class it overlaps and the slot left open during it.
        let logtime = app.descendants(matching: .any)["home.logtime"]
        XCTAssertTrue(logtime.waitForExistence(timeout: 10), "the Home tab does not show the logtime")
        XCTAssertTrue(logtime.label.contains("hr") || logtime.label.contains("min"), logtime.label)
        XCTAssertTrue(
            app.descendants(matching: .any)["home.baseline.40"].waitForExistence(timeout: 5),
            "the Home tab has no row for the 40-hour baseline")
        XCTAssertTrue(app.descendants(matching: .any)["home.baseline.80"].exists, "no row for the 80-hour baseline")
        let examRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.exam.'")).firstMatch
        XCTAssertTrue(examRow.waitForExistence(timeout: 10), "the Home tab lists no exam")
        XCTAssertTrue(examRow.label.contains("Exam Rank 02"), examRow.label)
        examRow.tap()
        let examSummary = app.descendants(matching: .any)["exam.summary"]
        XCTAssertTrue(examSummary.waitForExistence(timeout: 5), "the exam row did not open the exam sheet")
        for part in ["Exam Rank 02", "1 conflict"] {
            XCTAssertTrue(examSummary.label.contains(part), "the exam summary lacks \(part): \(examSummary.label)")
        }
        // The window's row, by identifier: a section header's label is its drawn text, uppercase on iOS 18 and
        // as written on iOS 26.
        let openSlot = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'exam.openSlot.'")).firstMatch
        XCTAssertTrue(
            openSlot.waitForExistence(timeout: 5), "the exam sheet does not list the slot left open during the exam")
        XCTAssertTrue(openSlot.label.contains("15 min"), openSlot.label)
        attachScreenshot(named: "detail-exam", whenStill: examSummary)
        app.buttons["exam.done"].tap()
        XCTAssertTrue(examSummary.waitForNonExistence(timeout: 5), "Done did not close the exam sheet")

        // The Week tab. The fake server hangs its week on the hour the grid opens at, so the blocks are on screen
        // whatever the time of day.
        tabBar.buttons["Week"].tap()
        let blocks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week.block.'"))
        let evaluation = blocks.matching(NSPredicate(format: "label CONTAINS 'Philosophers'")).firstMatch
        XCTAssertTrue(evaluation.waitForExistence(timeout: 10), "the week grid does not show the evaluation block")
        XCTAssertTrue(evaluation.label.hasPrefix("Evaluation, Philosophers, Evaluator, Monday"), evaluation.label)
        XCTAssertTrue(evaluation.label.hasSuffix("conflict"), evaluation.label)
        // The grid opens an hour before now and the fake server's pattern hangs on a daytime hour (docs/app-ios.md
        // §9): early and late in the day the blocks start off screen.
        let grid = app.scrollViews.firstMatch
        scrollGrid(grid, to: evaluation)
        XCTAssertTrue(evaluation.isHittable, "the evaluation block could not be scrolled into view")

        // A block opens its detail sheet: the summary on top, closed with Done.
        let summary = app.descendants(matching: .any)["detail.summary"]
        evaluation.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "the evaluation block did not open the detail sheet")
        for part in ["Philosophers", "Evaluator", "1 conflict"] {
            XCTAssertTrue(summary.label.contains(part), "the summary lacks \(part): \(summary.label)")
        }
        attachScreenshot(named: "detail-evaluation", whenStill: summary)
        app.buttons["detail.done"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "Done did not close the detail sheet")

        // The title is the week's range: the arrows and a swipe change it, Today brings it back. Next week also
        // holds the slot window to open: an open window loses the part that has begun (docs/app-ios.md §4), so by
        // the end of a week this week's are gone, while next week's are whole whatever the time.
        let thisWeek = app.navigationBars.firstMatch.identifier
        XCTAssertFalse(thisWeek.isEmpty, "the Week tab has no title")
        app.buttons["Next week"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForNonExistence(timeout: 5), "Next week did not move")
        let nextEvaluation = blocks.matching(NSPredicate(format: "label CONTAINS 'Philosophers'")).firstMatch
        XCTAssertTrue(nextEvaluation.waitForExistence(timeout: 10), "the next week was not loaded into the grid")
        scrollGrid(grid, to: nextEvaluation)
        let slotWindow = blocks.matching(NSPredicate(format: "label BEGINSWITH 'Open slot'")).firstMatch
        XCTAssertTrue(slotWindow.waitForExistence(timeout: 5), "next week's grid does not show a slot window")
        scrollGrid(grid, to: slotWindow)
        slotWindow.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "the slot window did not open the detail sheet")
        XCTAssertTrue(summary.label.contains("Open slot"), summary.label)
        attachScreenshot(named: "detail-slot-window", whenStill: summary)
        app.buttons["detail.done"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "Done did not close the detail sheet")
        app.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForExistence(timeout: 5), "Today did not come back")
        // A swipe over the grid's columns moves the week and is not taken for a long press: neither the placeholder
        // nor the dialog comes up (4b's SwiftUI gesture fired the moment the finger landed; the UIKit recognizer
        // waits the half second and fails as soon as the finger moves).
        let placeholder = app.descendants(matching: .any)["week.placeholder"]
        let addEvent = app.buttons["Add event"]
        grid.swipeRight()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForNonExistence(timeout: 5), "a swipe did not move")
        XCTAssertFalse(placeholder.exists, "a swipe over the grid put up the long-press placeholder")
        XCTAssertFalse(addEvent.exists, "a swipe over the grid opened the long-press dialog")
        app.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForExistence(timeout: 5), "Today did not come back")
        XCTAssertTrue(evaluation.waitForExistence(timeout: 5), "this week's blocks did not return")
        scrollGrid(grid, to: evaluation)
        // A tap on an empty spot — Sunday at the evaluation's hour, free in every week of the fake server — does
        // nothing either: no placeholder, no dialog, no sheet.
        let sundayX = grid.frame.minX + 34 + 6.5 * (grid.frame.width - 34) / 7
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: sundayX, dy: evaluation.frame.midY)).tap()
        sleep(1)
        XCTAssertFalse(placeholder.exists, "a tap on an empty spot put up the long-press placeholder")
        XCTAssertFalse(addEvent.exists, "a tap on an empty spot opened the long-press dialog")
        XCTAssertFalse(summary.exists, "a tap on an empty spot opened a detail sheet")

        tabBar.buttons["Upcoming"].tap()
        // The list is lazy and the rows sit where the week puts them: next Tuesday's slot window can be below the
        // fold (a Friday evening on an SE fills the first screen with the weekend) and the next Philosophers
        // evaluation a week away — scroll to each.
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 10), "the Upcoming list stayed empty")
        let slotRow = app.staticTexts["Open slot"].firstMatch
        scroll(app, toRow: slotRow)
        XCTAssertTrue(slotRow.exists, "the Upcoming list does not show the slot window")
        let evaluationRow = app.staticTexts["Philosophers"].firstMatch
        scroll(app, toRow: evaluationRow)
        XCTAssertTrue(evaluationRow.exists, "the Upcoming list does not show the evaluation")

        // The Timetable tab: the sample set, then a class added to it — on Saturday, where the sample has no class
        // whatever hour the week hangs on — and the grid shows the class.
        tabBar.buttons["Timetable"].tap()
        let sampleSet = app.descendants(matching: .any)["timetable.set.1"]
        XCTAssertTrue(sampleSet.waitForExistence(timeout: 10), "the Timetable tab does not list the sample set")
        sampleSet.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["timetable.item.1"].waitForExistence(timeout: 10),
            "the set's classes are not listed")
        app.buttons["Add weekly event"].firstMatch.tap()
        let title = app.textFields["timetable.item.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "the class editor did not open")
        title.tap()
        title.typeText("Rust workshop\n")
        app.descendants(matching: .any)["timetable.cell.0.day"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Saturday"].waitForExistence(timeout: 5), "the day menu did not open")
        app.buttons["Saturday"].tap()
        app.buttons["timetable.item.save"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10), "the editor did not close after saving")
        XCTAssertTrue(app.staticTexts["Rust workshop"].waitForExistence(timeout: 5), "the saved class is not listed")

        tabBar.buttons["Week"].tap()
        let newClass = blocks.matching(NSPredicate(format: "label BEGINSWITH 'Weekly event, Rust workshop, Saturday'"))
            .firstMatch
        XCTAssertTrue(newClass.waitForExistence(timeout: 10), "the grid does not show the class that was just saved")

        // An event from a long press on an empty spot: next week's Sunday — always ahead, inside the Upcoming
        // tab's two weeks, and free at the evaluation's hour — then its block, and its row in Upcoming.
        app.buttons["Next week"].tap()
        XCTAssertTrue(nextEvaluation.waitForExistence(timeout: 10), "the next week did not load")
        scrollGrid(grid, to: nextEvaluation)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: sundayX, dy: nextEvaluation.frame.midY))
            .press(forDuration: 0.8)
        XCTAssertTrue(addEvent.waitForExistence(timeout: 5), "the long press did not open the dialog")
        addEvent.tap()
        let eventTitle = app.textFields["event.title"]
        XCTAssertTrue(eventTitle.waitForExistence(timeout: 10), "the event editor did not open")
        eventTitle.tap()
        eventTitle.typeText("Board games\n")
        app.buttons["event.save"].tap()
        XCTAssertTrue(eventTitle.waitForNonExistence(timeout: 10), "the event editor did not close after saving")
        let newEvent = blocks.matching(NSPredicate(format: "label BEGINSWITH 'Event, Board games, Sunday'")).firstMatch
        XCTAssertTrue(newEvent.waitForExistence(timeout: 10), "the grid does not show the event that was just saved")
        app.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars[thisWeek].waitForExistence(timeout: 5), "Today did not come back")

        tabBar.buttons["Upcoming"].tap()
        // The fake server numbers the events it creates from 5000: this is the first and only one.
        let eventRow = app.descendants(matching: .any)["upcoming.row.event:5000"]
        for _ in 0..<10 where !eventRow.exists {
            app.swipeUp()
        }
        XCTAssertTrue(eventRow.exists, "the Upcoming list does not show the event that was just saved")
        eventRow.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "the row did not open the detail sheet")
        XCTAssertTrue(summary.label.contains("Board games"), summary.label)
        XCTAssertTrue(app.buttons["detail.edit"].exists, "an event's sheet has no Edit")
        app.buttons["detail.done"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "Done did not close the detail sheet")

        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings did not open")

        // A notification switch: off, and it stays off — the fake server stored the PUT and answered with it.
        // Above the switches: the permission, not decided yet after "Not now", so the button that asks.
        let created = app.switches["settings.notifyEvaluationCreated"]
        XCTAssertTrue(created.waitForExistence(timeout: 10), "the notification settings did not load")
        XCTAssertTrue(app.buttons["settings.pushTurnOn"].exists, "the notification section has no permission row")
        attachScreenshot(named: "settings-push-permission", whenStill: created)
        XCTAssertEqual(created.value as? String, "1", "the sample account starts with every kind on")
        // The switch's row takes a tap in the middle; the control itself sits at the trailing end.
        created.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let turnedOff = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: created)
        XCTAssertEqual(XCTWaiter().wait(for: [turnedOff], timeout: 5), .completed, "the switch did not turn off")
        sleep(1)  // the save goes out half a second after the change
        XCTAssertFalse(app.staticTexts["settings.issue"].exists, "a settings line says a save failed")

        // A feed: made from the sheet, its URL shown once, the sheet closed after the question, the feed listed.
        app.swipeUp()
        let feedsRow = app.buttons["settings.feeds"]
        for _ in 0..<4 where !feedsRow.isHittable {
            app.swipeUp()
        }
        feedsRow.tap()
        XCTAssertTrue(app.buttons["feeds.create"].waitForExistence(timeout: 5), "the feeds screen did not open")
        app.buttons["feeds.create"].tap()
        let createFeed = app.buttons["feed.create"]
        XCTAssertTrue(createFeed.waitForExistence(timeout: 5), "the feed sheet did not open")
        createFeed.tap()
        let feedURL = app.staticTexts["feed.url"]
        XCTAssertTrue(feedURL.waitForExistence(timeout: 10), "the URL screen did not appear")
        XCTAssertTrue(feedURL.label.hasPrefix("https://") && feedURL.label.hasSuffix(".ics"), feedURL.label)
        app.buttons["feed.url.done"].tap()
        // The confirmation's button. On iOS 26 and later the dialog is a popover and the identifier matches more
        // than one element in it; the last match is the button.
        let closes = app.buttons.matching(identifier: "feed.url.close")
        XCTAssertTrue(closes.firstMatch.waitForExistence(timeout: 5), "closing did not ask")
        closes.element(boundBy: closes.count - 1).tap()
        XCTAssertTrue(feedURL.waitForNonExistence(timeout: 5), "the URL screen did not close")
        XCTAssertTrue(app.buttons["feed.row.1"].waitForExistence(timeout: 5), "the new feed is not listed")
        app.navigationBars.buttons.firstMatch.tap()  // back to Settings

        // The bell on the Week tab: the history, with the fake server's newest notification.
        tabBar.buttons["Week"].tap()
        let bell = app.buttons["week.notifications"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5), "the Week toolbar has no bell")
        bell.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["notification.row.9000"].waitForExistence(timeout: 10),
            "the notification history shows no row")
        XCTAssertTrue(app.staticTexts["Evaluation in 15 minutes"].exists, "the newest notification's title is missing")
        app.navigationBars.buttons.firstMatch.tap()  // back to the week
        XCTAssertTrue(evaluation.waitForExistence(timeout: 5), "the grid did not come back")

        // The account section is far down the form: scroll to the login, then log out.
        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings did not come back")
        let login = app.staticTexts["demo"]
        for _ in 0..<6 where !login.exists {
            app.swipeUp()
        }
        XCTAssertTrue(login.exists, "the account section does not show the login")
        // Log out is three rows under the login; on a 667 pt screen it can still be just below the edge.
        let logOut = app.buttons["Log out"]
        for _ in 0..<4 where !logOut.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertTrue(logOut.waitForExistence(timeout: 5), "the account section has no Log out")
        // The end of the form: Delete account is offered on the demo account too (docs/app-ios.md §12-10) and the
        // About section links to the pages App Store Connect points at (§4). Links open the browser: not tapped.
        let support = app.descendants(matching: .any)["settings.support"]
        for _ in 0..<4 where !support.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertTrue(support.waitForExistence(timeout: 5), "the About section has no Support link")
        let privacyPolicy = app.descendants(matching: .any)["settings.privacyPolicy"]
        XCTAssertTrue(privacyPolicy.exists, "the About section has no Privacy policy link")
        XCTAssertTrue(app.buttons["settings.deleteAccount"].exists, "the demo account has no Delete account")
        XCTAssertTrue(logOut.isHittable, "Log out left the screen while scrolling to the About section")
        logOut.tap()
        XCTAssertTrue(app.buttons["Log in with 42"].waitForExistence(timeout: 10), "login screen did not return")

        // Started by a tapped notification (docs/app-ios.md §5.3): the route is taken once the session is restored
        // and the first agenda is in. An evaluation reminder opens its evaluation; a slot reminder opens next
        // week's window, whole whatever the hour.
        app.terminate()
        app.launchArguments = ["-uiTesting", "-uiTestSignedIn", "-uiTestOpenPush", "eval_reminder"] + languageArguments
        app.launch()
        XCTAssertTrue(summary.waitForExistence(timeout: 20), "the evaluation reminder did not open the detail sheet")
        XCTAssertTrue(summary.label.contains("Philosophers"), summary.label)
        app.buttons["detail.done"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "Done did not close the detail sheet")
        XCTAssertFalse(notNow.exists, "the permission sheet came up without being asked for")

        app.terminate()
        app.launchArguments = ["-uiTesting", "-uiTestSignedIn", "-uiTestOpenPush", "slot_reminder"] + languageArguments
        app.launch()
        XCTAssertTrue(summary.waitForExistence(timeout: 20), "the slot reminder did not open the detail sheet")
        XCTAssertTrue(summary.label.contains("Open slot"), summary.label)
        app.buttons["detail.done"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "Done did not close the detail sheet")
        XCTAssertTrue(
            app.navigationBars[thisWeek].waitForNonExistence(timeout: 5), "the grid did not move to the window's week")

        // An exam reminder (1.1) opens the exam's sheet on the Home tab: next week's Friday exam, always ahead.
        app.terminate()
        app.launchArguments = ["-uiTesting", "-uiTestSignedIn", "-uiTestOpenPush", "exam_reminder"] + languageArguments
        app.launch()
        XCTAssertTrue(examSummary.waitForExistence(timeout: 20), "the exam reminder did not open the exam sheet")
        XCTAssertTrue(examSummary.label.contains("Exam Rank 02"), examSummary.label)
        app.buttons["exam.done"].tap()
        XCTAssertTrue(examSummary.waitForNonExistence(timeout: 5), "Done did not close the exam sheet")
        XCTAssertTrue(tabBar.buttons["Home"].isSelected, "the exam reminder did not bring the Home tab up")
    }

    /// Drags the grid until `block` sits well inside the part of it that is in view — under the header and clear
    /// of the tab bar, which floats over the grid's bottom and takes a touch meant for a block there. The grid
    /// opens an hour before now (design.md §5.6) while the fake server's pattern hangs on the next hour, so late in
    /// the day the blocks start above the first screen and in the small hours below it. A short press first, so
    /// that the grid's long press does not take the drag; a hold at the end, so that the drag does not fling.
    @MainActor
    private func scrollGrid(_ grid: XCUIElement, to block: XCUIElement) {
        let band = (grid.frame.minY + 16)...(grid.frame.maxY - 140)
        for _ in 0..<12 where !band.contains(block.frame.midY) {
            let above = block.frame.midY < band.lowerBound
            let from = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.35 : 0.65))
            let to = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.65 : 0.35))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.3)
            usleep(300_000)
        }
    }

    /// Swipes the list down, then back up, until `row` is on screen — the rows are lazy.
    @MainActor
    private func scroll(_ app: XCUIApplication, toRow row: XCUIElement) {
        for _ in 0..<8 where !row.exists {
            app.swipeUp()
        }
        for _ in 0..<12 where !row.exists {
            app.swipeDown()
        }
    }

    /// Keeps a screenshot in the result bundle once `element` has stopped moving and what is in it has finished
    /// appearing (a sheet is caught halfway otherwise: sliding up, its symbols and text still fading in). The
    /// detail sheets are pictured from here: nothing can tap from the command line.
    /// `xcrun xcresulttool export attachments --path TestResults.xcresult --output-path <folder>` takes them out.
    @MainActor
    private func attachScreenshot(named name: String, whenStill element: XCUIElement) {
        var frame = element.frame
        for _ in 0..<20 {
            usleep(150_000)
            let next = element.frame
            if next == frame { break }
            frame = next
        }
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
