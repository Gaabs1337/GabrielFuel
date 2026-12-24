import XCTest

/// End-to-end UI tests that drive the real app in the Simulator and capture
/// screenshots as attachments. The DEBUG DummyDataSeeder seeds ~90 days of data
/// on first launch, so the app lands on Home (onboarding skipped) with content.
///
/// Every test launches with `-uiTestReset` so the store is wiped+reseeded to a
/// deterministic snapshot anchored to today before each run.
final class GabrielFuelUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Launches a fresh, deterministic app instance on Home.
    @discardableResult
    private func launchAppOnHome(file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 30),
                      "App did not reach the Home screen", file: file, line: line)
        return app
    }

    /// Opens the global AddFoodSheet via the centre "+" FAB. One retry: right
    /// after a sheet dismissal "Heute" is already hittable while the old sheet
    /// is still animating out, and iOS silently drops a present() fired into
    /// that window — a pure test-pacing artifact, not a user-reachable race.
    private func openAddFoodSheet(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let fab = app.buttons["fab.add"]
        XCTAssertTrue(fab.waitForExistence(timeout: 10), "FAB not found", file: file, line: line)
        fab.tap()
        if !app.staticTexts["Essen loggen"].waitForExistence(timeout: 5) {
            fab.tap()
            XCTAssertTrue(app.staticTexts["Essen loggen"].waitForExistence(timeout: 10),
                          "AddFoodSheet did not present (even after retry)", file: file, line: line)
        }
    }

    /// The first element (button or static text) whose label contains `text`.
    private func firstElement(in app: XCUIApplication, labelContains text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", text)
        let button = app.buttons.matching(predicate).firstMatch
        if button.exists { return button }
        return app.staticTexts.matching(predicate).firstMatch
    }

    /// Types into the food-search field (identified by `addfood.search`).
    private func typeSearch(_ app: XCUIApplication, _ query: String, file: StaticString = #filePath, line: UInt = #line) {
        let searchMode = app.buttons["Lebensmittel suchen"]
        XCTAssertTrue(searchMode.waitForExistence(timeout: 10), "Search mode not found", file: file, line: line)
        searchMode.tap()
        let field = app.textFields["addfood.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Search field not found", file: file, line: line)
        field.tap()
        field.typeText(query)
    }

    /// Drags in small steps until `element`'s centre sits in the middle band of
    /// the screen (25%–75% height). XCUITest taps at AX-frame coordinates and
    /// does not auto-scroll, so edge-positioned rows (status-bar / tab-bar
    /// bands) silently swallow synthesized taps.
    private func centerOnScreen(_ element: XCUIElement, in app: XCUIApplication,
                                maxSteps: Int = 8) {
        let screen = app.frame
        for _ in 0..<maxSteps {
            let mid = element.frame.midY
            if mid > screen.height * 0.25 && mid < screen.height * 0.75 { return }
            let delta = mid - screen.height * 0.5
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            let end = start.withOffset(CGVector(dx: 0, dy: -max(min(delta, 250), -250)))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
    }

    // MARK: - 0. Launch

    /// The last Home card (water) must scroll fully clear of the tab bar and FAB.
    func test_homeBottom_waterCardScrollsAboveTabBar() throws {
        let app = launchAppOnHome()
        let water = app.buttons["Wasser hinzufügen"]
        XCTAssertTrue(water.waitForExistence(timeout: 5), "Water card not found")
        let fab = app.buttons["fab.add"]
        // Scroll to the very end: swipes until the card stops moving.
        var lastY = CGFloat.infinity
        for _ in 0..<12 where abs(water.frame.minY - lastY) > 1 {
            lastY = water.frame.minY
            app.swipeUp()
        }
        XCTAssertLessThan(water.frame.maxY, fab.frame.minY, "Water card is hidden behind the tab bar")
    }

    /// A typed sentence becomes several foods, is logged with one tap, and can be undone.
    func test_sentence_logsWholeMeal() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        app.buttons["Mahlzeit in einem Satz beschreiben"].tap()
        let input = app.descendants(matching: .any)["sentence.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("2 Semmeln mit Butter und eine Banane")
        let add = app.buttons["sentence.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Nothing was understood")
        XCTAssertTrue(app.buttons["Alle 3 hinzufügen"].waitForExistence(timeout: 10) || add.label.contains("3"))
        shot(app, "sentence-understood")
        add.tap()
        XCTAssertTrue(app.staticTexts["3 Lebensmittel hinzugefügt"].waitForExistence(timeout: 10))
        app.buttons["Rückgängig"].tap()
        XCTAssertTrue(app.staticTexts["3 Lebensmittel hinzugefügt"].waitForNonExistence(timeout: 5))
    }

    /// A search with no hits offers barcode, label photo and manual entry; the
    /// label shortcut opens the new-food form with the query as its name.
    func test_searchWithoutHits_offersScanLabelAndManual() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        typeSearch(app, "Xqzvbnw")
        XCTAssertTrue(app.staticTexts["search.noResults"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["search.notFound.barcode"].exists)
        XCTAssertTrue(app.buttons["search.notFound.manual"].exists)
        let label = app.buttons["search.notFound.label"]
        XCTAssertTrue(label.exists)
        shot(app, "notFound")
        label.tap()
        XCTAssertTrue(app.textFields["Xqzvbnw"].waitForExistence(timeout: 10)
                      || app.textFields.containing(NSPredicate(format: "value == %@", "Xqzvbnw")).firstMatch.waitForExistence(timeout: 5),
                      "New-food form did not open with the query as its name")
    }

    /// Typos still find the staple.
    func test_searchTypo_findsBanane() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        typeSearch(app, "Bananne")
        XCTAssertTrue(firstElement(in: app, labelContains: "Banane").waitForExistence(timeout: 10))
    }

    /// Saving a suggested combo shows the premium meal card; its pill logs it.
    func test_mealsTab_savesSuggestionAndLogsFromCard() throws {
        let app = launchAppOnHome()
        app.buttons["Mahlzeiten"].firstMatch.tap()
        shot(app, "mealsTab")
        let save = app.buttons["Als Mahlzeit speichern"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "No combo suggestion seeded")
        save.tap()
        let name = app.textFields["z.B. Mein Frühstück"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        if (name.value as? String ?? "").isEmpty || name.value as? String == "z.B. Mein Frühstück" {
            name.typeText("Mein Frühstück")
        }
        app.navigationBars.buttons["Speichern"].tap()
        let log = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'meals.log.'")).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 10), "Meal card not shown")
        shot(app, "mealCard")
        log.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'hinzugefügt'")).firstMatch
            .waitForExistence(timeout: 5), "Logging from the card showed no confirmation")
    }

    func test_launch_lands_on_home() throws {
        let app = launchAppOnHome()
        shot(app, "01_Home")
    }

    func test_targetReached_offersMaintenanceAndValidatedNewGoal() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestTargetReached"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 30))

        let reached = app.staticTexts["ZIEL ERREICHT"]
        XCTAssertTrue(reached.waitForExistence(timeout: 10), "Reached-goal transition missing")
        XCTAssertTrue(app.buttons["goalReached.maintain"].exists)
        XCTAssertTrue(app.buttons["goalReached.newGoal"].exists)
        shot(app, "05_Target_reached_choices")

        // The card can sit low enough that the tab bar covers its last button.
        let newGoal = app.buttons["goalReached.newGoal"]
        var attempts = 0
        while newGoal.frame.maxY > app.frame.maxY - 120 && attempts < 4 {
            app.swipeUp(velocity: .slow)
            attempts += 1
        }
        newGoal.tap()
        XCTAssertTrue(app.staticTexts["Neues Ziel"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.textFields["newGoal.targetWeight"].exists)
        XCTAssertTrue(app.buttons["newGoal.apply"].isEnabled)
        shot(app, "06_New_goal_sheet")

        app.buttons["Abbrechen"].tap()
        XCTAssertTrue(app.buttons["goalReached.maintain"].waitForExistence(timeout: 8))
        app.buttons["goalReached.maintain"].tap()
        let retired = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: reached
        )
        XCTAssertEqual(XCTWaiter.wait(for: [retired], timeout: 8), .completed,
                       "Maintenance did not retire the achieved target")
        shot(app, "07_Maintain_target_retired")
    }

    func test_stats_showWeeklyReviewAndForecastWindow() throws {
        let app = launchAppOnHome()
        app.buttons["Stats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Statistiken"].waitForExistence(timeout: 12))

        let adaptiveTile = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Adaptiv,")
        ).firstMatch
        // The tile sits below the fold of a lazy grid.
        for _ in 0..<4 where !adaptiveTile.isHittable { app.swipeUp() }
        XCTAssertTrue(adaptiveTile.waitForExistence(timeout: 8))
        adaptiveTile.tap()
        XCTAssertTrue(app.otherElements["stats.weeklyReview"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["DEINE WOCHE"].exists)
        shot(app, "43_Weekly_review")

        app.buttons["BackButton"].tap()
        let weightTile = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Gewicht,")
        ).firstMatch
        for _ in 0..<4 where !weightTile.isHittable { app.swipeDown() }
        XCTAssertTrue(weightTile.waitForExistence(timeout: 8))
        weightTile.tap()
        XCTAssertTrue(app.staticTexts["Prognose"].waitForExistence(timeout: 8))
        let quality = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Datenqualität:")
        ).firstMatch
        XCTAssertTrue(quality.exists, "Forecast does not expose data quality")
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Wochen bis")
        ).firstMatch.exists)
        shot(app, "44_Forecast_window")
    }

    func test_freshInstall_onboardingExplainsCompleteFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestFreshInstall"]
        app.launch()

        let pageTitles = [
            "GabrielFuel",
            "Mahlzeiten loggen",
            "Adaptiver Modus",
            "Kalorien & Aktivität synchronisieren?",
            "Sanfte Reminder?",
            "Ziel & Werte",
        ]

        for (index, title) in pageTitles.enumerated() {
            XCTAssertTrue(
                app.staticTexts[title].waitForExistence(timeout: index == 0 ? 30 : 8),
                "Onboarding page \(index + 1) missing: \(title)"
            )
            XCTAssertTrue(app.staticTexts["\(index + 1) / \(pageTitles.count)"].exists)
            shot(app, "00_Onboarding_\(index + 1)")
            if index < pageTitles.count - 1 {
                app.buttons["onboarding.next"].tap()
            }
        }

        XCTAssertEqual(app.buttons["onboarding.next"].label, "Los geht's")
    }

    func test_newFoodForm_offersLabelPhotoAndBarcode() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        let field = app.textFields["addfood.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("qxqzz")
        let create = app.buttons["search.notFound.manual"]
        XCTAssertTrue(create.waitForExistence(timeout: 5), "create button missing for an unknown food")
        create.tap()
        XCTAssertTrue(app.buttons["newFood.scanLabel.photo"].waitForExistence(timeout: 5), "label photo option missing")
        XCTAssertTrue(app.buttons["newFood.barcode.scan"].exists, "barcode option missing")
    }

    func test_addFood_usesFourModesWithScannerInSearchField() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)

        for mode in [
            "Lebensmittel suchen",
            "Mahlzeit in einem Satz beschreiben",
            "Kalorien schnell hinzufügen",
            "Gespeicherte Mahlzeit hinzufügen",
        ] {
            XCTAssertTrue(app.buttons[mode].waitForExistence(timeout: 5),
                          "Add-food mode \(mode) is missing")
        }
        XCTAssertFalse(app.buttons["Verlauf öffnen"].exists,
                       "History is the empty-search state, not a separate mode")

        // Search is the landing view: the field is visible without switching
        // modes, and the empty query shows the history scopes underneath.
        XCTAssertTrue(app.textFields["addfood.search"].waitForExistence(timeout: 5),
                      "Search field is not part of the landing view")
        for scope in ["Diese Mahlzeit", "Alle", "Favoriten"] {
            XCTAssertTrue(app.buttons[scope].exists,
                          "History scope \(scope) is missing")
        }
        shot(app, "02_AddFood_Landing")

        // The barcode scanner opens from the search field and closes back to it.
        let scan = app.buttons["addfood.scan"]
        XCTAssertTrue(scan.exists, "Barcode button is missing from the search field")
        scan.tap()
        let closeScanner = app.buttons["addfood.closeScanner"]
        XCTAssertTrue(closeScanner.waitForExistence(timeout: 5), "Scanner did not open")
        shot(app, "03_AddFood_Scanner")
        closeScanner.tap()
        XCTAssertTrue(app.textFields["addfood.search"].waitForExistence(timeout: 5),
                      "Closing the scanner did not return to search")
    }

    // MARK: - 1. Search finds & ranks

    func test_search_finds_expected_foods() throws {
        let app = launchAppOnHome()

        let cases: [(query: String, expect: String, shotName: String)] = [
            ("Banane", "Banane", "10_Search_Banane"),
            ("Big Mac", "Big Mac", "11_Search_BigMac"),
            ("ESN", "ESN", "12_Search_ESN"),
            ("Matcha Latte", "Matcha Latte", "13_Search_MatchaLatte"),
            // The broader nöm catalog has many valid prefix hits. A specific
            // query verifies the staple remains reachable and highly ranked.
            ("nöm Vollmilch", "NÖM Vollmilch", "14_Search_NOEM"),
            ("Manner Original Neapolitaner", "Manner Original Neapolitaner", "15_Search_Manner"),
            ("Vegavita Hafer Barista", "Vegavita Hafer Barista", "16_Search_VegavitaBarista"),
        ]

        for c in cases {
            openAddFoodSheet(app)
            typeSearch(app, c.query)

            // Active search hides recents, so the best result must be visible
            // immediately above the keyboard — no diary-scrolling scavenger hunt.
            // PREFIX-match on the row id: CONTAINS also matched incidental OFF
            // products ("Bananensaft…") whose firstMatch could sit behind the
            // keyboard depending on network results — flaky by design.
            let match = app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH %@ AND identifier CONTAINS[c] %@",
                            "search.result.", c.expect)
            ).firstMatch
            XCTAssertTrue(match.waitForExistence(timeout: 10),
                          "No result cell containing \"\(c.expect)\" for query \"\(c.query)\"")
            XCTAssertTrue(match.isHittable,
                          "Top result \"\(c.expect)\" is not immediately tappable")
            XCTAssertFalse(app.staticTexts["Zuletzt geloggt"].exists,
                           "Recents must not push results below the keyboard while searching")
            shot(app, c.shotName)

            // Close the sheet for the next iteration.
            app.buttons["addfood.done"].tap()
            XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 10),
                          "Did not return Home after cancelling AddFoodSheet")
        }
    }

    func test_searchPlusLogsImmediatelyAndUndoRemovesIt() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        typeSearch(app, "Banane")

        let add = app.buttons["Banane hinzufügen"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Banane has no one-tap add action")
        add.tap()

        // Logged immediately — no selection bar, just the undo notice.
        XCTAssertTrue(app.staticTexts["Banane hinzugefügt"].waitForExistence(timeout: 5),
                      "One tap did not log the food")
        XCTAssertFalse(app.buttons["1 Lebensmittel hinzufügen"].exists,
                       "A batch commit bar must no longer exist")
        let undo = app.buttons["Rückgängig"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "Immediate log has no undo action")
        XCTAssertTrue(undo.isHittable, "Undo exists but is not visibly tappable")
        shot(app, "15_Search_one_tap_logged")

        undo.tap()
        XCTAssertFalse(app.staticTexts["Banane hinzugefügt"].exists,
                       "Undo confirmation remained after undo")

        // A second food logs on its own, again with one tap.
        let search = app.textFields["addfood.search"]
        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Banane".count)
                        + "Haferflocken")
        let second = app.buttons["Haferflocken hinzufügen"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10), "Haferflocken has no one-tap add action")
        second.tap()
        XCTAssertTrue(app.staticTexts["Haferflocken hinzugefügt"].waitForExistence(timeout: 5),
                      "Second one-tap log was not confirmed")
    }

    func test_historyComboLogsAllFoodsAndUndoesThemTogether() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        // Seeded combos are breakfast combos; the FAB picks the slot by time of day.
        app.buttons["Frühstück"].firstMatch.tap()

        let combo = app.buttons["history.comboSuggestion"]
        XCTAssertTrue(combo.waitForExistence(timeout: 10), "No seeded combo suggestion in history")
        combo.tap()

        XCTAssertTrue(app.staticTexts["Kombi hinzugefügt"].waitForExistence(timeout: 5),
                      "Combo was not logged immediately")
        let undo = app.buttons["Rückgängig"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "Combo log has no undo action")
        shot(app, "16_History_combo_logged")
        undo.tap()
        XCTAssertFalse(app.staticTexts["Kombi hinzugefügt"].exists,
                       "Undo confirmation remained after undoing the combo")
    }

    // MARK: - 1b. Historical entry reuse

    /// Regression for TestFlight feedback: tapping yesterday's logged food must
    /// open the edit/portion surface immediately with its stored amount, without
    /// making the user add the food again first.
    func test_yesterdayEntry_opensWithStoredPortion() throws {
        let app = launchAppOnHome()

        let previousDay = app.buttons["home.previousDay"]
        XCTAssertTrue(previousDay.waitForExistence(timeout: 10), "Previous-day button missing")
        previousDay.tap()
        XCTAssertTrue(app.staticTexts["Gestern"].waitForExistence(timeout: 10),
                      "Home did not navigate to yesterday")

        // The deterministic seed has a 1.25× Banana entry at yesterday's breakfast.
        let banana = app.buttons["entry.Frühstück.Banane"]
        XCTAssertTrue(banana.waitForExistence(timeout: 10), "Yesterday's Banana entry missing")
        centerOnScreen(banana, in: app)
        // press(0.1) ≈ real finger tap — see test_todayEntry_opensEditSheet.
        banana.press(forDuration: 0.1)

        XCTAssertTrue(app.staticTexts["Eintrag"].waitForExistence(timeout: 10),
                      "Tapping a historical entry did not open its edit sheet")
        let quantity = app.otherElements["portion.quantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 10), "Stored portion control missing")
        XCTAssertEqual(quantity.value as? String, "1,25", "Stored amount was not restored")
        // The reuse button sits below the macro sections — Form rows are lazy,
        // so scroll the sheet before asserting it exists.
        let reuse = app.buttons["Heute mit dieser Menge loggen"]
        var sheetSwipes = 0
        while !reuse.exists && sheetSwipes < 4 {
            app.swipeUp()
            sheetSwipes += 1
        }
        XCTAssertTrue(reuse.waitForExistence(timeout: 5),
                      "Historical entry cannot be reused directly")
        shot(app, "16_Yesterday_stored_portion")
    }

    // MARK: - 1c. Row tap opens the edit sheet (today)

    /// Regression for "entries don't react": rows scrolled into the band behind
    /// the tab bar dropped taps entirely (fixed by moving the tab bar into a
    /// safeAreaInset so content can't underlap it anymore).
    func test_todayEntry_opensEditSheet() throws {
        let app = launchAppOnHome()
        let row = app.buttons["entry.Frühstück.Haferflocken"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "today's Haferflocken row missing")
        centerOnScreen(row, in: app)
        row.tap()
        XCTAssertTrue(app.staticTexts["Eintrag"].waitForExistence(timeout: 8),
                      "row tap did not open the edit sheet")
        shot(app, "17_Edit_sheet_from_row")
    }

    /// Home rows live in a ScrollView, so swiping is custom: a fling deletes right
    /// away (undo toast follows), a short slow drag opens the row on its action
    /// button, and neither may switch the day.
    func test_homeIncompleteDayToggle_marksAndUnmarks() throws {
        let app = launchAppOnHome()
        let toggle = app.buttons["home.incompleteDay"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "incomplete-day row missing on a logged day")
        centerOnScreen(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "nicht markiert")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "markiert")
        XCTAssertTrue(app.staticTexts["Zählt nicht für deine Bedarfsschätzung"].exists)
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "nicht markiert")
    }

    func test_homeRowSwipe_deletesWithUndoAndDuplicates() throws {
        let app = launchAppOnHome()
        let row = app.buttons["entry.Frühstück.Haferflocken"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "today's Haferflocken row missing")
        centerOnScreen(row, in: app)

        // Fling left = full swipe → deleted, with undo.
        row.swipeLeft()
        XCTAssertTrue(app.buttons["Rückgängig"].waitForExistence(timeout: 5), "no undo toast after a full swipe")
        XCTAssertTrue(app.staticTexts["Heute"].exists, "row swipe switched the day")
        app.buttons["Rückgängig"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "undo did not bring the row back")
        centerOnScreen(row, in: app)

        // Short slow drag left → row stays open on Löschen; a tap on the row closes it.
        slowDrag(row, by: -110)
        let delete = app.buttons["entry.swipe.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "short left swipe did not reveal Löschen")
        shot(app, "18_Row_swipe_delete")
        row.tap()
        XCTAssertFalse(app.staticTexts["Eintrag"].waitForExistence(timeout: 2),
                       "tapping an open row should only close it")
        XCTAssertTrue(delete.waitForNonExistence(timeout: 3), "tap did not close the open row")

        // Short slow drag right → Nochmal logs a second copy.
        let copies = app.buttons.matching(identifier: "entry.Frühstück.Haferflocken")
        let before = copies.count
        slowDrag(row, by: 110)
        let duplicate = app.buttons["entry.swipe.duplicate"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5), "short right swipe did not reveal Nochmal")
        duplicate.tap()
        let deadline = Date().addingTimeInterval(5)
        while copies.count == before && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        XCTAssertEqual(copies.count, before + 1, "Nochmal did not log a second Haferflocken")
        XCTAssertTrue(app.staticTexts["Heute"].exists, "row swipe switched the day")
    }

    /// A slow horizontal drag from the row's centre, so it lands short of a full swipe.
    private func slowDrag(_ element: XCUIElement, by dx: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: dx, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 150, thenHoldForDuration: 0.1)
    }

    // MARK: - 2. Meal picker routing (the user's original bug)

    /// Core fix: logging via the FAB with the meal-slot picker set to Snacks must
    /// land the entry under the Snacks slot on Home — not under the time-of-day
    /// default slot the FAB seeds.
    func test_mealPicker_routesLogToSnacks() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)

        // The meal-slot picker exposes all four segments.
        XCTAssertTrue(app.buttons["Snacks"].firstMatch.waitForExistence(timeout: 10), "Meal picker not found")
        for slot in ["Frühstück", "Mittag", "Abend", "Snacks"] {
            XCTAssertTrue(app.buttons[slot].firstMatch.exists, "Meal picker missing chip \(slot)")
        }
        shot(app, "20_MealPicker_segments")

        // Select Snacks BEFORE logging.
        app.buttons["Snacks"].firstMatch.tap()

        // Log a uniquely-named entry via Quick-Add. Quick-Add writes straight to
        // the selected meal type with no portion picker, so it exercises the
        // meal-slot routing deterministically (no flaky recents-row coordinate
        // taps). The marker name can't collide with any seeded food, so finding it
        // under Snacks unambiguously proves the picker routed the log there.
        let quickAddMode = app.buttons["Kalorien schnell hinzufügen"]
        XCTAssertTrue(quickAddMode.waitForExistence(timeout: 10), "Quick-Add mode not found")
        quickAddMode.tap()

        let marker = "ZZSnackprobe"
        let nameField = app.textFields["quickadd.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10), "Quick-Add name field not found")
        nameField.tap()
        if let current = nameField.value as? String, !current.isEmpty {
            nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        nameField.typeText(marker)

        let kcal = app.textFields["quickadd.kcal"]
        XCTAssertTrue(kcal.waitForExistence(timeout: 10), "kcal field missing")
        kcal.tap(); kcal.typeText("222")

        app.buttons["Hinzufügen"].firstMatch.tap()

        // Logged immediately; the sheet stays open for more until "Fertig".
        XCTAssertTrue(app.buttons["Rückgängig"].waitForExistence(timeout: 5),
                      "Quick-Add did not log immediately")
        let done = app.buttons["addfood.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), "Done button missing")
        done.tap()

        // Back on Home after explicitly finishing the still-open composer.
        XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 15),
                      "Did not return Home after logging")

        // Sanity: the entry logged at all (proves the write path). Scroll it in.
        let markerAnywhere = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", marker)).firstMatch
        var findSwipes = 0
        while !markerAnywhere.exists && findSwipes < 12 {
            app.swipeUp()
            findSwipes += 1
        }
        XCTAssertTrue(markerAnywhere.waitForExistence(timeout: 10),
                      "\(marker) did not appear on Home — Quick-Add did not log")

        // The slot-scoped row id ("entry.Snacks.<name>") proves the meal-slot
        // picker routed the log to Snacks (the user's original bug) — a marker
        // wrongly logged to another slot would carry that slot's id instead.
        let markerInSnacks = app.buttons["entry.Snacks.\(marker)"]
        XCTAssertTrue(markerInSnacks.waitForExistence(timeout: 10),
                      "\(marker) did NOT land under the Snacks slot — meal-picker routing bug")
        shot(app, "21_Snacks_has_marker")
    }

    // MARK: - 2b. Per-slot "Von gestern übernehmen" chip

    /// Direction 5 reserves at most one contextual nudge. Yesterday-repeat rows
    /// must never stack across several meal cards and compete with a learned combo.
    func test_contextualSuggestion_neverStacksAcrossMealSlots() throws {
        let app = launchAppOnHome()
        let nudges = app.buttons.matching(
            NSPredicate(format: "identifier CONTAINS %@", ".copyYesterday")
        )
        XCTAssertLessThanOrEqual(nudges.count, 1, "Home is showing competing contextual nudges")
        shot(app, "25_Contextual_nudge")
    }

    // MARK: - 3. Quick-Add macros

    func test_quickAdd_macros_persist() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)

        // Switch to the Quick-Add method.
        let quickAddMode = app.buttons["Kalorien schnell hinzufügen"]
        XCTAssertTrue(quickAddMode.waitForExistence(timeout: 10), "Quick-Add mode not found")
        quickAddMode.tap()

        // The macro fields must exist.
        let kcal = app.textFields["quickadd.kcal"]
        let protein = app.textFields["quickadd.protein"]
        let carbs = app.textFields["quickadd.carbs"]
        let fat = app.textFields["quickadd.fat"]
        XCTAssertTrue(kcal.waitForExistence(timeout: 10), "kcal field missing")
        XCTAssertTrue(protein.exists, "protein field missing")
        XCTAssertTrue(carbs.exists, "carbs field missing")
        XCTAssertTrue(fat.exists, "fat field missing")

        // Fill the form.
        let nameField = app.textFields["Beschreibung"]
        if nameField.exists {
            nameField.tap()
            // Clear the default "Quick-Add" text, then type our name.
            if let current = nameField.value as? String, !current.isEmpty {
                nameField.tap()
                nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
            }
            nameField.typeText("Testsnack")
        }
        kcal.tap();    kcal.typeText("200")
        protein.tap(); protein.typeText("20")
        carbs.tap();   carbs.typeText("10")
        fat.tap();     fat.typeText("5")

        shot(app, "30_QuickAdd_filled")

        app.buttons["Hinzufügen"].firstMatch.tap()

        // Logged immediately; the sheet stays open for more until "Fertig".
        XCTAssertTrue(app.buttons["Rückgängig"].waitForExistence(timeout: 5),
                      "Quick-Add did not log immediately")
        let done = app.buttons["addfood.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), "Done button missing")
        done.tap()

        // Finish the composer, then assert the entry logged
        // by finding a "Testsnack" row somewhere on Home.
        XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 15),
                      "Did not return Home after Quick-Add")
        let testsnack = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Testsnack")).firstMatch
        if !testsnack.exists { app.swipeUp() }
        XCTAssertTrue(testsnack.waitForExistence(timeout: 10),
                      "Quick-Add entry \"Testsnack\" did not appear on Home")
        shot(app, "31_QuickAdd_logged")
    }

    // MARK: - 3b. Goal celebration

    /// Logging the calories that land the day inside the goal window pops a
    /// "Kalorienziel erreicht" banner on the hero after the composer closes.
    func test_reachingCalorieGoal_celebratesOnHome() throws {
        let app = launchAppOnHome()

        // Read "… N von G" from the ring and log exactly what is missing.
        let ring = app.descendants(matching: .any)["home.calorieRing"]
        XCTAssertTrue(ring.waitForExistence(timeout: 10), "Calorie ring missing")
        let numbers = ring.label
            .replacingOccurrences(of: ".", with: "")
            .split { !$0.isNumber }
            .compactMap { Int($0) }
        let eaten = numbers.dropLast().last ?? 0
        let goal = numbers.last ?? 0
        let missing = goal - eaten
        try XCTSkipIf(goal == 0 || missing <= 0, "Seed day already at or over goal")

        openAddFoodSheet(app)
        let quickAddMode = app.buttons["Kalorien schnell hinzufügen"]
        XCTAssertTrue(quickAddMode.waitForExistence(timeout: 10), "Quick-Add mode not found")
        quickAddMode.tap()
        let kcal = app.textFields["quickadd.kcal"]
        XCTAssertTrue(kcal.waitForExistence(timeout: 10), "kcal field missing")
        kcal.tap(); kcal.typeText(String(missing))
        app.buttons["Hinzufügen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Rückgängig"].waitForExistence(timeout: 5), "Quick-Add did not log")
        app.buttons["addfood.done"].tap()

        let banner = app.descendants(matching: .any)["home.goalReached"]
        XCTAssertTrue(banner.waitForExistence(timeout: 4), "No goal celebration after reaching the calorie goal")
        XCTAssertTrue(banner.label.contains("Kalorienziel"), "Banner names the wrong goal: \(banner.label)")
        shot(app, "32_Goal_celebration")
    }

    // MARK: - 3c. Portion picker preview

    /// The portion picker previews today's budget and logs from its bottom CTA.
    func test_portionPicker_previewsDayAndAddsFromBottomButton() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        XCTAssertTrue(app.descendants(matching: .any)["addfood.budget"].waitForExistence(timeout: 5),
                      "Add sheet shows no day budget")
        shot(app, "40_AddSheet_premium")
        typeSearch(app, "Banane")
        let row = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier CONTAINS[c] %@", "search.result.", "Banane")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No Banane result")
        row.tap()

        let impact = app.descendants(matching: .any)["portion.dayImpact"]
        XCTAssertTrue(impact.waitForExistence(timeout: 8), "Portion picker has no day preview")
        let add = app.buttons["portion.add"]
        XCTAssertTrue(add.exists && add.isHittable, "Bottom add button missing")
        shot(app, "41_PortionPicker_premium")
        add.tap()
        XCTAssertTrue(app.staticTexts["Banane hinzugefügt"].waitForExistence(timeout: 5),
                      "Bottom button did not log the portion")
        shot(app, "42_AddSheet_toast")
    }

    // MARK: - 3d. Stats day drill-down and weigh-in details

    func test_statsWeekRing_opensDaySheetAndJumpsToDiary() throws {
        let app = launchAppOnHome()
        app.buttons["Stats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Statistiken"].waitForExistence(timeout: 12))

        let labels = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        let today = labels[Calendar.current.component(.weekday, from: Date()) - 1]
        let ring = app.buttons["stats.day.\(today)"]
        XCTAssertTrue(ring.waitForExistence(timeout: 8), "Week ring for today missing")
        ring.tap()

        let openDiary = app.buttons["statsDay.openDiary"]
        XCTAssertTrue(openDiary.waitForExistence(timeout: 6), "Day sheet did not open")
        shot(app, "45_Stats_day_sheet")
        openDiary.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.calorieRing"].waitForExistence(timeout: 8),
                      "Diary jump did not land on Home")
    }

    func test_weightChart_pinsWeighInWithContext() throws {
        let app = launchAppOnHome()
        app.buttons["Stats"].firstMatch.tap()
        let weightTile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Gewicht,")).firstMatch
        XCTAssertTrue(weightTile.waitForExistence(timeout: 8))
        weightTile.tap()

        let hint = app.staticTexts["Tippe auf einen Punkt für Details"]
        XCTAssertTrue(hint.waitForExistence(timeout: 8), "Weight chart has no tap hint")
        // The chart sits right above the hint: tap into its right half.
        let chartPoint = hint.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 120, dy: -70))
        chartPoint.tap()

        let pinned = app.descendants(matching: .any)["weight.pinned"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 5), "Tapping the chart did not pin a weigh-in")
        shot(app, "46_Weight_pinned")
        app.buttons["weight.openDay"].tap()
        XCTAssertTrue(app.buttons["statsDay.openDiary"].waitForExistence(timeout: 6),
                      "Weigh-in did not open its day")
    }

    func test_emojiPicker_overridesFoodEmoji() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)
        typeSearch(app, "Banane")
        let row = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier CONTAINS[c] %@", "search.result.", "Banane")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let emoji = app.buttons["portion.emoji"]
        XCTAssertTrue(emoji.waitForExistence(timeout: 8), "Portion header emoji is not tappable")
        emoji.tap()
        let strawberry = app.buttons["🍓"]
        XCTAssertTrue(strawberry.waitForExistence(timeout: 5), "Emoji picker did not open")
        shot(app, "47_Emoji_picker")
        strawberry.tap()
        XCTAssertFalse(app.buttons["🍓"].waitForExistence(timeout: 1.5), "Picker stayed open after choosing")

        // The choice can be undone with "Automatisch".
        emoji.tap()
        let reset = app.buttons["emojiPicker.reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5), "Chosen emoji has no reset")
        reset.tap()
    }

    // MARK: - 3e. Fasting

    func test_fasting_startsFromHome_andEndsWithAMeal() throws {
        let app = launchAppOnHome()
        let start = app.buttons["fasting.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8), "No fasting card on Home")
        start.tap()
        XCTAssertTrue(app.buttons["fasting.end"].waitForExistence(timeout: 5), "Fast did not start")
        shot(app, "48_Fasting_home_active")

        app.descendants(matching: .any)["fasting.card"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["fasting.hero"].waitForExistence(timeout: 5),
                      "Fasting sheet did not open")
        app.buttons["fasting.plan.18"].tap()
        shot(app, "49_Fasting_sheet")
        app.buttons["Fertig"].firstMatch.tap()

        // A real meal ends the fast.
        openAddFoodSheet(app)
        let quickAddMode = app.buttons["Kalorien schnell hinzufügen"]
        XCTAssertTrue(quickAddMode.waitForExistence(timeout: 10))
        quickAddMode.tap()
        let kcal = app.textFields["quickadd.kcal"]
        XCTAssertTrue(kcal.waitForExistence(timeout: 10))
        kcal.tap(); kcal.typeText("450")
        app.buttons["Hinzufügen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Rückgängig"].waitForExistence(timeout: 5))
        app.buttons["addfood.done"].tap()
        // The fast lasted seconds (a mis-tap by the rules): it ends without a
        // summary and the card is back to "start".
        XCTAssertTrue(app.buttons["fasting.start"].waitForExistence(timeout: 6),
                      "Logging a meal did not end the fast")
        XCTAssertFalse(app.descendants(matching: .any)["fasting.ended"].exists)
        shot(app, "50_Fasting_ended")
    }

    // MARK: - 4. Tab smoke

    func test_tabs_load_without_crashing() throws {
        let app = launchAppOnHome()

        // Stats
        app.buttons["Stats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Statistiken"].waitForExistence(timeout: 15),
                      "Stats tab did not load")
        shot(app, "40_Stats")

        // Mahlzeiten
        app.buttons["Mahlzeiten"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Mahlzeiten"].waitForExistence(timeout: 15),
                      "Mahlzeiten tab did not load")
        XCTAssertTrue(app.buttons["Neue Mahlzeit anlegen"].waitForExistence(timeout: 5),
                      "Mahlzeiten create action is missing")
        shot(app, "41_Mahlzeiten")

        // Mehr / Einstellungen
        app.buttons["Mehr"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Einstellungen"].waitForExistence(timeout: 15),
                      "Mehr tab did not load")
        shot(app, "42_Profil")

        // Back Home
        app.buttons["Heute"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 15),
                      "Did not return to Home")
    }

    func test_savedMeal_embeddedQuickLogOffersUndo() throws {
        let app = launchAppOnHome()
        app.buttons["Mahlzeiten"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Mahlzeiten"].waitForExistence(timeout: 15),
                      "Mahlzeiten tab did not load")

        let suggestion = app.buttons["Als Mahlzeit speichern"].firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10),
                      "No deterministic meal suggestion available")
        suggestion.tap()

        let builderTitle = app.navigationBars["Mahlzeit"]
        XCTAssertTrue(builderTitle.waitForExistence(timeout: 10),
                      "Recipe builder did not open")
        let name = app.textFields["z.B. Mein Frühstück"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Recipe name field missing")
        name.tap()
        name.typeText("Test-Frühstück")
        let save = app.buttons["Speichern"]
        XCTAssertTrue(save.isEnabled, "Prefilled meal suggestion has no ingredients")
        save.tap()

        let builderDismissed = NSPredicate(format: "exists == false")
        expectation(for: builderDismissed, evaluatedWith: builderTitle)
        waitForExpectations(timeout: 10)
        shot(app, "43_Mahlzeiten_after_save")

        if !app.staticTexts["Deine Mahlzeiten"].exists {
            app.swipeUp()
        }

        XCTAssertTrue(app.staticTexts["Deine Mahlzeiten"].waitForExistence(timeout: 10),
                      "Embedded saved-meals section did not appear")
        XCTAssertTrue(app.staticTexts["Test-Frühstück"].waitForExistence(timeout: 5),
                      "Saved meal row is missing")
        shot(app, "43_Mahlzeiten_populated")

        let quickLog = app.buttons["Test-Frühstück sofort loggen"]
        XCTAssertTrue(quickLog.waitForExistence(timeout: 5),
                      "One-tap meal log action is missing")
        quickLog.tap()
        let undo = app.buttons["Rückgängig"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2),
                      "Undo affordance did not appear after quick log")
        XCTAssertTrue(undo.isHittable,
                      "Undo affordance exists in accessibility but is not visibly tappable")
        shot(app, "44_Mahlzeiten_quicklog_undo")
        undo.tap()
    }

    // MARK: - 5. Attribution (Datenquellen)

    func test_profil_shows_datenquellen_attribution() throws {
        let app = launchAppOnHome()
        app.buttons["Mehr"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Einstellungen"].waitForExistence(timeout: 15),
                      "Mehr tab did not load")

        // Scroll down to find the "Datenquellen" section.
        let datenquellen = app.staticTexts["Datenquellen"]
        var attempts = 0
        while !datenquellen.exists && attempts < 12 {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(datenquellen.waitForExistence(timeout: 5),
                      "Datenquellen section header not found in Profil")

        // The attribution body mentions BLS + OpenFoodFacts.
        let attribution = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "OpenFoodFacts")).firstMatch
        XCTAssertTrue(attribution.waitForExistence(timeout: 5),
                      "OpenFoodFacts attribution text not found")
        shot(app, "50_Profil_Datenquellen")
    }

    func test_settings_backupOpensShareSheet() throws {
        let app = launchAppOnHome()
        app.buttons["Mehr"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Einstellungen"].waitForExistence(timeout: 15),
                      "Mehr tab did not load")

        let export = app.buttons["settings.backup.export"]
        var attempts = 0
        while !export.isHittable && attempts < 12 {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(app.buttons["settings.backup.import"].exists, "restore button missing")
        export.tap()

        // The system share sheet hosts its targets in "ActivityListView".
        let shareSheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(shareSheet.waitForExistence(timeout: 10), "share sheet with the backup did not open")
        shot(app, "51_Backup_ShareSheet")
    }

    /// Trying adaptive mode and going back has to bring the user's own goal back,
    /// not one from an earlier round.
    func test_staticGoal_survivesSwitchingToAdaptiveAndBack() throws {
        let app = launchAppOnHome()
        app.buttons["Mehr"].firstMatch.tap()
        let goal = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kalorienziel'")).firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 15))
        goal.tap()
        let fixed = app.buttons["Statisch"], adaptive = app.buttons["Adaptiv"]
        XCTAssertTrue(fixed.waitForExistence(timeout: 10))
        fixed.tap()
        let field = app.textFields["goal.kcal"]
        func number() -> String { (field.value as? String ?? "").filter(\.isNumber) }
        for typed in ["2500", "2700"] {
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            // At the right edge, so the cursor is behind the last digit.
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + typed)
            // The keyboard's button; the one in the navigation bar closes the sheet.
            app.toolbars.buttons["Fertig"].tap()
            XCTAssertEqual(number(), typed, "typed goal was changed")
            adaptive.tap()
            XCTAssertTrue(app.staticTexts["Aktuelles Ziel"].waitForExistence(timeout: 5))
            fixed.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertEqual(number(), typed, "own goal lost")
        }
    }

    /// "Kilojoule anzeigen" once changed only some screens. Walks through the app
    /// with it on: no kcal may be left anywhere.
    func test_kilojoules_showOnEveryScreen() throws {
        let app = launchAppOnHome()

        func expectOnlyKJ(_ screen: String, file: StaticString = #filePath, line: UInt = #line) {
            shot(app, "60_kJ_\(screen)")
            let left = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'kcal' OR label CONTAINS 'Kilokalorien'"))
            XCTAssertEqual(left.allElementsBoundByIndex.map(\.label), [], "\(screen) still shows kcal", file: file, line: line)
            let kj = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'kJ' OR label CONTAINS 'Kilojoule'"))
            XCTAssertTrue(kj.firstMatch.exists, "\(screen) shows no kJ", file: file, line: line)
        }

        // Load Stats first: a screen that is already open has to follow too.
        app.buttons["Stats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["DIESE WOCHE"].waitForExistence(timeout: 15))
        app.buttons["Mehr"].firstMatch.tap()
        let toggle = app.switches["Kilojoule anzeigen"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 15), "kJ switch missing")
        var attempts = 0
        while !toggle.isHittable && attempts < 8 { app.swipeUp(); attempts += 1 }
        centerOnScreen(toggle, in: app)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1", "kJ switch did not turn on")

        app.buttons["Stats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Ø kJ / Tag"].waitForExistence(timeout: 10), "open Stats did not follow")
        expectOnlyKJ("Stats")
        app.buttons["Mahlzeiten"].firstMatch.tap()
        expectOnlyKJ("Mahlzeiten")
        app.buttons["Heute"].firstMatch.tap()
        XCTAssertTrue(app.buttons["fab.add"].waitForExistence(timeout: 10))
        expectOnlyKJ("Home")

        openAddFoodSheet(app)
        typeSearch(app, "Banane")
        let banane = app.buttons["Banane hinzufügen"].firstMatch
        XCTAssertTrue(banane.waitForExistence(timeout: 10))
        expectOnlyKJ("Suche")

        // Typed numbers are kJ as well: 418 kJ is 100 kcal.
        app.buttons["Kalorien schnell hinzufügen"].tap()
        let field = app.textFields["quickadd.kcal"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("418")
        expectOnlyKJ("Schnelleingabe")
        app.buttons["Hinzufügen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Rückgängig"].waitForExistence(timeout: 5))
        app.buttons["addfood.done"].tap()
        XCTAssertTrue(firstElement(in: app, labelContains: "418 kJ").waitForExistence(timeout: 10),
                      "typed 418 kJ came back as another amount")
    }
}

/// Photographs every screen and sheet in light and dark, for design reviews.
/// Each step that cannot be reached fails on its own without ending the tour.
final class VisualTourTests: XCTestCase {
    private var app = XCUIApplication()
    private var suffix = ""

    override func setUpWithError() throws { continueAfterFailure = true }

    private func launch(dark: Bool, argument: String = "-uiTestReset") {
        app = XCUIApplication()
        suffix = dark ? "dark" : "light"
        app.launchArguments = [argument, "-appAppearance", suffix]
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "tour_\(name)_\(suffix)"
        a.lifetime = .keepAlways
        add(a)
    }

    private func element(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR identifier == %@", prefix, prefix)).firstMatch
    }

    @discardableResult
    private func tap(_ prefix: String, line: UInt = #line) -> Bool {
        let e = element(prefix)
        // Rows further down only exist once they were scrolled near.
        for _ in 0..<8 where !e.waitForExistence(timeout: 2) { app.swipeUp() }
        guard e.exists else { XCTFail("\(prefix) not found", line: line); return false }
        for _ in 0..<8 where !e.isHittable { app.swipeUp(velocity: .slow) }
        e.tap()
        return true
    }

    private func settle() { Thread.sleep(forTimeInterval: 1.0) }

    private func tourSettings(dark: Bool) {
        launch(dark: dark)
        tap("Mehr"); settle(); shot("settings")
        if tap("Kalorienziel") {
            settle(); shot("goal")
            tap("Fertig"); settle()
        }
        app.swipeUp(); settle(); shot("settings2")
        // The row's label starts with its icon, so it is found by its text.
        let reminders = app.staticTexts["Erinnerungen"].firstMatch
        XCTAssertTrue(reminders.waitForExistence(timeout: 5))
        reminders.tap(); settle(); shot("notifications")
        app.buttons["BackButton"].tap(); settle()
        app.swipeUp(); settle(); shot("settings3")
    }

    private func tourStats(dark: Bool) {
        launch(dark: dark)
        for name in ["Kalorien", "Gewicht", "Makros", "Am häufigsten", "Adhärenz", "Adaptiv"] {
            tap("Stats"); settle()
            if name == "Kalorien" { shot("stats") }
            guard tap("\(name),") else { continue }
            settle(); shot("stats_\(name)")
            app.swipeUp(); settle(); shot("stats_\(name)2")
            if name == "Gewicht" {
                app.swipeDown(); app.swipeDown()
                tap("Gewichtsverlauf bearbeiten"); settle(); shot("weightHistory"); tap("Fertig"); settle()
                tap("Gewicht eintragen"); settle(); shot("addWeight"); tap("Abbrechen"); settle()
            }
            app.buttons["BackButton"].tap(); settle()
        }
    }

    private func tourHome(dark: Bool) {
        launch(dark: dark)
        XCTAssertTrue(app.buttons["fab.add"].waitForExistence(timeout: 30)); settle()
        shot("home"); app.swipeUp(); settle(); shot("home2"); app.swipeUp(); settle(); shot("home3")
        tap("Wasser hinzufügen"); settle(); shot("water"); tap("Fertig"); settle()
        tap("Mahlzeiten"); settle(); shot("meals")
        tap("Neue Mahlzeit anlegen"); settle(); shot("recipeBuilder"); tap("Abbrechen"); settle()
        tap("Heute"); settle()
        app.buttons["fab.add"].tap(); settle(); shot("add")
        tap("Kalorien schnell hinzufügen"); settle(); shot("quickAdd")
        tap("Lebensmittel suchen"); settle()
        let field = app.textFields["addfood.search"]
        if field.waitForExistence(timeout: 5) {
            field.tap(); field.typeText("qxqzz")
            tap("search.notFound.manual"); settle(); shot("newFood")
            app.swipeUp(); settle(); shot("newFood2")
        }
    }

    /// Everything that opens from an entry, a card or a search hit.
    private func tourSheets(dark: Bool) {
        launch(dark: dark)
        tap("entry.Frühstück.Haferflocken"); settle(); shot("editEntry")
        tap("Abbrechen"); settle()
        tap("fasting.start"); settle()
        app.descendants(matching: .any)["fasting.card"].firstMatch.tap(); settle(); shot("fasting")
        tap("Fertig"); settle()
        app.buttons["fab.add"].tap(); settle()
        tap("Mahlzeit in einem Satz beschreiben"); settle(); shot("sentence")
        tap("Gespeicherte Mahlzeit"); settle(); shot("addMeals")
        tap("Lebensmittel suchen"); settle()
        let field = app.textFields["addfood.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("Banane")
        let hit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.result.'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10)); shot("searchResults")
        hit.tap(); settle(); shot("portion")
        // Last, because the workout form asks for Apple Health access.
        app.terminate(); launch(dark: dark)
        XCTAssertTrue(app.buttons["fab.add"].waitForExistence(timeout: 30))
        app.swipeUp(); app.swipeUp()
        app.staticTexts["Apple Health nicht verbunden"].firstMatch.tap(); settle(); shot("workouts")
        tap("Manuell erfassen"); settle(); shot("logWorkout")
    }

    private func tourOnboarding(dark: Bool) {
        launch(dark: dark, argument: "-uiTestFreshInstall")
        for page in 1...6 {
            XCTAssertTrue(app.buttons["onboarding.next"].waitForExistence(timeout: 30)); settle()
            shot("onboarding\(page)")
            if page < 6 { app.buttons["onboarding.next"].tap() }
        }
        app.buttons["onboarding.next"].tap(); settle(); shot("emptyHome")
        tap("Stats"); settle(); shot("emptyStats")
        tap("Mahlzeiten"); settle(); shot("emptyMeals")
        tap("Mehr"); settle()
        tap("Tägliches Kalorienziel"); settle(); shot("goalStatic")
        tap("Adaptiv"); settle(); shot("adaptiveIntro")
        tap("Weiter zum Setup"); settle(); shot("adaptiveSetup1")
        tap("Weiter"); settle(); shot("adaptiveSetup2")
        tap("Ohne Apple Health"); settle(); shot("adaptiveSetup3")
    }

    func test_settings_light() { tourSettings(dark: false) }
    func test_settings_dark() { tourSettings(dark: true) }
    func test_stats_light() { tourStats(dark: false) }
    func test_stats_dark() { tourStats(dark: true) }
    func test_home_light() { tourHome(dark: false) }
    func test_home_dark() { tourHome(dark: true) }
    func test_sheets_light() { tourSheets(dark: false) }
    func test_sheets_dark() { tourSheets(dark: true) }
    func test_onboarding_light() { tourOnboarding(dark: false) }
    func test_onboarding_dark() { tourOnboarding(dark: true) }
}
