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
        if !app.staticTexts["Lebensmittel hinzufügen"].waitForExistence(timeout: 5) {
            fab.tap()
            XCTAssertTrue(app.staticTexts["Lebensmittel hinzufügen"].waitForExistence(timeout: 10),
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

    func test_launch_lands_on_home() throws {
        let app = launchAppOnHome()
        shot(app, "01_Home")
    }

    // MARK: - 1. Search finds & ranks

    func test_search_finds_expected_foods() throws {
        let app = launchAppOnHome()

        let cases: [(query: String, expect: String, shotName: String)] = [
            ("Banane", "Banane", "10_Search_Banane"),
            ("Big Mac", "Big Mac", "11_Search_BigMac"),
            ("ESN", "ESN", "12_Search_ESN"),
            ("Matcha Latte", "Matcha Latte", "13_Search_MatchaLatte"),
            // AT-brand expansion: umlaut-folded brand prefix + sweets classic.
            ("nöm", "NÖM Vollmilch", "14_Search_NOEM"),
            ("Manner", "Manner Original Neapolitaner", "15_Search_Manner"),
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
            XCTAssertFalse(app.staticTexts["Zuletzt verwendet"].exists,
                           "Recents must not push results below the keyboard while searching")
            shot(app, c.shotName)

            // Close the sheet for the next iteration.
            app.buttons["Abbrechen"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Heute"].waitForExistence(timeout: 10),
                          "Did not return Home after cancelling AddFoodSheet")
        }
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

        XCTAssertTrue(app.staticTexts["Eintrag bearbeiten"].waitForExistence(timeout: 10),
                      "Tapping a historical entry did not open its edit sheet")
        let quantity = app.otherElements["portion.quantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 10), "Stored portion control missing")
        XCTAssertEqual(quantity.value as? String, "1.25", "Stored amount was not restored")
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
        XCTAssertTrue(app.staticTexts["Eintrag bearbeiten"].waitForExistence(timeout: 8),
                      "row tap did not open the edit sheet")
        shot(app, "17_Edit_sheet_from_row")
    }

    // MARK: - 2. Meal picker routing (the user's original bug)

    /// Core fix: logging via the FAB with the meal-slot picker set to Snacks must
    /// land the entry under the Snacks slot on Home — not under the time-of-day
    /// default slot the FAB seeds.
    func test_mealPicker_routesLogToSnacks() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)

        // The meal-slot picker exposes all four segments.
        let mealPicker = app.segmentedControls["addfood.mealPicker"]
        XCTAssertTrue(mealPicker.waitForExistence(timeout: 10), "Meal picker not found")
        for slot in ["Frühstück", "Mittag", "Abend", "Snacks"] {
            XCTAssertTrue(mealPicker.buttons[slot].exists, "Meal picker missing segment \(slot)")
        }
        shot(app, "20_MealPicker_segments")

        // Select Snacks BEFORE logging.
        mealPicker.buttons["Snacks"].tap()

        // Log a uniquely-named entry via Quick-Add. Quick-Add writes straight to
        // the selected meal type with no portion picker, so it exercises the
        // meal-slot routing deterministically (no flaky recents-row coordinate
        // taps). The marker name can't collide with any seeded food, so finding it
        // under Snacks unambiguously proves the picker routed the log there.
        let methodPicker = app.segmentedControls["addfood.methodPicker"]
        XCTAssertTrue(methodPicker.waitForExistence(timeout: 10), "Method picker not found")
        methodPicker.buttons["Quick-Add"].tap()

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

        // Back on Home. The sheet dismisses itself after logging.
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

    /// The seeder logs NO snack today (daysAgo%5==0) but one yesterday, so a
    /// fresh install deterministically shows the yesterday-chip on the Snacks
    /// slot. Tapping it must copy yesterday's snack into today's slot.
    func test_emptySlot_copyYesterday_chip() throws {
        let app = launchAppOnHome()

        let chip = app.buttons["mealSlot.Snacks.copyYesterday"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "Yesterday-chip not in hierarchy")
        var swipes = 0
        while !chip.isHittable && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        shot(app, "25_Snacks_yesterday_chip")
        XCTAssertTrue(chip.isHittable, "Yesterday-chip never became visible")
        chip.tap()

        // The chip disappears (slot filled) and the copied snack appears under
        // Snacks — the seeder's yesterday snack is Mandeln.
        let copied = app.buttons["entry.Snacks.Mandeln"]
        XCTAssertTrue(copied.waitForExistence(timeout: 10),
                      "Snacks slot did not fill after tapping the yesterday-chip")
        XCTAssertFalse(chip.exists, "Chip still visible after copying")
        shot(app, "26_Snacks_filled_from_yesterday")
    }

    // MARK: - 3. Quick-Add macros

    func test_quickAdd_macros_persist() throws {
        let app = launchAppOnHome()
        openAddFoodSheet(app)

        // Switch to the Quick-Add method tab.
        let methodPicker = app.segmentedControls["addfood.methodPicker"]
        XCTAssertTrue(methodPicker.waitForExistence(timeout: 10), "Method picker not found")
        methodPicker.buttons["Quick-Add"].tap()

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

        // The sheet dismisses on success → back on Home. Assert the entry logged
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

    // MARK: - 4. Tab smoke

    func test_tabs_load_without_crashing() throws {
        let app = launchAppOnHome()

        // Stats
        app.buttons["Stats"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Verlauf"].waitForExistence(timeout: 15),
                      "Stats tab did not load")
        shot(app, "40_Stats")

        // Mahlzeiten
        app.buttons["Mahlzeiten"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Mahlzeiten"].waitForExistence(timeout: 15),
                      "Mahlzeiten tab did not load")
        shot(app, "41_Mahlzeiten")

        // Mehr / Einstellungen
        app.buttons["Mehr"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Einstellungen"].waitForExistence(timeout: 15),
                      "Mehr tab did not load")
        shot(app, "42_Profil")

        // Back Home
        app.buttons["Heute"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["TAGESÜBERSICHT"].waitForExistence(timeout: 15),
                      "Did not return to Home")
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
}
