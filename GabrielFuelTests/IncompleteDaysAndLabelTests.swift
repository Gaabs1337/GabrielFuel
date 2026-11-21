import XCTest
@testable import GabrielFuel

final class IncompleteDaysTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "IncompleteDaysTests")
        defaults.removePersistentDomain(forName: "IncompleteDaysTests")
    }

    func test_markAndUnmark_roundTrips() {
        let day = TestDates.dateFor(daysAgo: 2)
        XCTAssertFalse(IncompleteDays.isMarked(day, defaults: defaults))
        IncompleteDays.setMarked(true, for: day, defaults: defaults)
        XCTAssertTrue(IncompleteDays.isMarked(day, defaults: defaults))
        IncompleteDays.setMarked(false, for: day, defaults: defaults)
        XCTAssertFalse(IncompleteDays.isMarked(day, defaults: defaults))
    }

    func test_markedDay_isSkippedEvenWhenAboveCompletenessThreshold() {
        let full = TestDates.dateFor(daysAgo: 1)
        let half = TestDates.dateFor(daysAgo: 2)
        let logs = [
            LogEntry(foodName: "a", calories: 2000, mealType: .lunch, date: full),
            LogEntry(foodName: "b", calories: 1100, mealType: .lunch, date: half),
        ]
        // 1100 passes the 50 % heuristic on its own …
        XCTAssertEqual(
            AdaptiveAlgorithmService.completeDayIntakes(logs, referenceTarget: 2000, markedIncomplete: []).count, 2
        )
        // … but a day the user marked never counts.
        let intakes = AdaptiveAlgorithmService.completeDayIntakes(
            logs, referenceTarget: 2000, markedIncomplete: [IncompleteDays.key(for: half)]
        )
        XCTAssertEqual(intakes, [2000])
    }
}

final class NutritionLabelParserTests: XCTestCase {
    func test_germanTable_perHundredColumnWins() {
        let rows = [
            "Nährwerte pro 100 g pro Portion (30 g)",
            "Brennwert 1046 kJ / 250 kcal 314 kJ / 75 kcal",
            "Fett 9,5 g 2,9 g",
            "davon gesättigte Fettsäuren 3,2 g 1,0 g",
            "Kohlenhydrate 30 g 9,0 g",
            "davon Zucker 12 g 3,6 g",
            "Ballaststoffe 2,1 g 0,6 g",
            "Eiweiß 5,3 g 1,6 g",
            "Salz 0,4 g 0,12 g",
        ]
        let r = NutritionLabelParser.parse(rows: rows)
        XCTAssertEqual(r.calories, 250)
        XCTAssertEqual(r.fat, 9.5)
        XCTAssertEqual(r.carbs, 30)
        XCTAssertEqual(r.sugar, 12)
        XCTAssertEqual(r.fiber, 2.1)
        XCTAssertEqual(r.protein, 5.3)
        XCTAssertEqual(r.salt, 0.4)
        XCTAssertFalse(r.isLiquid)
        XCTAssertEqual(r.foundCount, 7)
    }

    func test_englishLiquid_kilojoulesOnly_sodiumToSalt() {
        let rows = [
            "Nutrition per 100 ml",
            "Energy 180 kJ",
            "Fat 0 g",
            "of which saturates 0 g",
            "Carbohydrate 10.6 g",
            "of which sugars 10.6 g",
            "Protein 0 g",
            "Sodium 0.02 g",
        ]
        let r = NutritionLabelParser.parse(rows: rows)
        XCTAssertEqual(r.calories, 43)
        XCTAssertEqual(r.fat, 0)
        XCTAssertEqual(r.carbs, 10.6)
        XCTAssertEqual(r.sugar, 10.6)
        XCTAssertEqual(r.salt, 0.05)
        XCTAssertTrue(r.isLiquid)
    }

    func test_cellsOnSameLine_areJoinedIntoRows() {
        let fragments: [NutritionLabelParser.Fragment] = [
            .init(text: "9,5 g", midY: 0.701, minX: 0.6, height: 0.03),
            .init(text: "Fett", midY: 0.70, minX: 0.1, height: 0.03),
            .init(text: "Eiweiß", midY: 0.60, minX: 0.1, height: 0.03),
            .init(text: "5,3 g", midY: 0.598, minX: 0.6, height: 0.03),
        ]
        XCTAssertEqual(NutritionLabelParser.rows(from: fragments), ["Fett 9,5 g", "Eiweiß 5,3 g"])
    }

    func test_implausibleValues_areDropped() {
        let r = NutritionLabelParser.parse(rows: ["Fett 95 g", "Eiweiß 250 g", "Brennwert 2400 kcal"])
        XCTAssertEqual(r.fat, 95)
        XCTAssertNil(r.protein)
        XCTAssertNil(r.calories)
    }

    // Fragments laid out like a photo: label column, then two value columns.
    private func table(_ header: (String, String), _ rows: [(String, String, String)]) -> [NutritionLabelParser.Fragment] {
        var out: [NutritionLabelParser.Fragment] = [
            .init(text: header.0, midY: 0.9, minX: 0.5, maxX: 0.62, height: 0.03),
            .init(text: header.1, midY: 0.9, minX: 0.7, maxX: 0.9, height: 0.03),
        ]
        for (i, row) in rows.enumerated() {
            let y = 0.85 - Double(i) * 0.05
            out.append(.init(text: row.0, midY: y, minX: 0.1, maxX: 0.3, height: 0.03))
            out.append(.init(text: row.1, midY: y, minX: 0.5, maxX: 0.58, height: 0.03))
            out.append(.init(text: row.2, midY: y, minX: 0.7, maxX: 0.78, height: 0.03))
        }
        return out
    }

    func test_portionColumnFirst_picksHundredGramColumn() {
        let r = NutritionLabelParser.parse(fragments: table(("pro Portion (30 g)", "pro 100 g"), [
            ("Brennwert", "75 kcal", "250 kcal"), ("Fett", "2,9 g", "9,5 g"), ("Eiweiß", "1,6 g", "5,3 g"),
        ]))
        XCTAssertEqual(r.calories, 250)
        XCTAssertEqual(r.fat, 9.5)
        XCTAssertEqual(r.protein, 5.3)
    }

    func test_ingredientList_isIgnored() {
        let r = NutritionLabelParser.parse(rows: [
            "Zutaten: Weizenmehl, Zucker 18%, Palmfett, Salz",
            "Brennwert 250 kcal", "Kohlenhydrate 30 g", "davon Zucker 12 g", "Salz 0,4 g",
        ])
        XCTAssertEqual(r.sugar, 12)
        XCTAssertEqual(r.salt, 0.4)
    }

    func test_gramReadAsNine_isRepaired() {
        let r = NutritionLabelParser.parse(rows: ["Kohlenhydrate 30 g", "davon Zucker 129 3,6 g", "Eiweiß 1,69 0,5 g"])
        XCTAssertEqual(r.sugar, 12)
        XCTAssertEqual(r.protein, 1.6)
    }

    func test_garbledKcalInHundredColumn_fallsBackToKilojoules() {
        let r = NutritionLabelParser.parse(fragments: table(("pro 100 g", "pro Portion"), [
            ("Brennwert", "1046 kJ / 250 kcbl", "314 kJ / 75 kcal"),
        ]))
        XCTAssertEqual(r.calories, 250)
    }

    func test_missingKcal_isEstimatedFromMacros_andSugarAboveCarbsDropped() {
        let r = NutritionLabelParser.parse(rows: ["Fett 10 g", "Kohlenhydrate 20 g", "davon Zucker 25 g", "Eiweiß 5 g"])
        XCTAssertEqual(r.calories, 190)
        XCTAssertTrue(r.caloriesEstimated)
        XCTAssertNil(r.sugar)
    }
}

// MARK: - Weekly recap

final class WeeklyRecapTests: XCTestCase {
    /// A fixed Sunday so the week is Monday 10. – Sunday 16. November 2025.
    private let sunday = Calendar.current.date(from: DateComponents(year: 2025, month: 11, day: 16, hour: 12))!

    private func log(_ kcal: Double, daysBefore: Int) -> LogEntry {
        LogEntry(foodName: "x", calories: kcal, mealType: .lunch,
                 date: Calendar.current.date(byAdding: .day, value: -daysBefore, to: sunday)!)
    }

    func test_counts_logged_days_hits_and_average_for_the_week() {
        let entries = [log(2_000, daysBefore: 0), log(1_950, daysBefore: 1), log(2_050, daysBefore: 2),
                       log(1_000, daysBefore: 3), log(2_000, daysBefore: 4),
                       log(9_999, daysBefore: 7)] // previous week, ignored
        let recap = WeeklyRecap.make(entries: entries, weighings: [], goal: 2_000, now: sunday)
        XCTAssertNotNil(recap)
        XCTAssertTrue(recap!.body.contains("5/7 Tage geloggt"), recap!.body)
        XCTAssertTrue(recap!.body.contains("4 im Ziel"), recap!.body)
        XCTAssertTrue(recap!.body.contains("Ø 1.800 kcal") || recap!.body.contains("Ø 1,800 kcal"), recap!.body)
        XCTAssertEqual(recap!.title, "Solide Woche 👍")
    }

    func test_no_recap_without_logs_this_week() {
        XCTAssertNil(WeeklyRecap.make(entries: [log(2_000, daysBefore: 8)], weighings: [], goal: 2_000, now: sunday))
    }
}

// MARK: - Fasting

@MainActor
final class FastingStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "FastingStoreTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func test_meal_ends_fast_but_black_coffee_does_not() {
        let store = FastingStore(defaults: defaults)
        store.start(at: Date().addingTimeInterval(-10 * 3600))
        store.noteMealLogged(kcal: 4, loggedFor: Date())
        XCTAssertNotNil(store.active, "black coffee must not break the fast")
        store.noteMealLogged(kcal: 420, loggedFor: Date())
        XCTAssertNil(store.active)
        XCTAssertEqual(store.justEnded?.hours() ?? 0, 10, accuracy: 0.05)
        XCTAssertEqual(store.history.count, 1)
    }

    func test_logging_for_another_day_keeps_fast_running() {
        let store = FastingStore(defaults: defaults)
        store.start(at: Date().addingTimeInterval(-3 * 3600))
        store.noteMealLogged(kcal: 600, loggedFor: Date().addingTimeInterval(-86_400 * 2))
        XCTAssertNotNil(store.active)
    }

    func test_mis_tap_under_fifteen_minutes_is_not_saved() {
        let store = FastingStore(defaults: defaults)
        store.start()
        store.end()
        XCTAssertTrue(store.history.isEmpty)
    }

    func test_state_survives_relaunch_and_goal_follows_plan() {
        let store = FastingStore(defaults: defaults)
        store.updateActiveGoal(hours: 18)
        store.start(at: Date().addingTimeInterval(-3600))
        let relaunched = FastingStore(defaults: defaults)
        XCTAssertEqual(relaunched.plan.hours, 18)
        XCTAssertEqual(relaunched.active?.goalHours, 18)
        XCTAssertEqual(relaunched.plan.label, "18:6")
    }

    func test_phases_follow_hours() {
        XCTAssertEqual(FastingPhase.current(hours: 2).title, "Verdauung")
        XCTAssertEqual(FastingPhase.current(hours: 13).title, "Fettverbrennung")
        XCTAssertEqual(FastingPhase.current(hours: 16).title, "Ketose beginnt")
        XCTAssertEqual(FastingPhase.next(after: 13)?.title, "Ketose beginnt")
        XCTAssertEqual(FastingPlan(hours: 23).label, "OMAD")
    }
}

extension FastingStoreTests {
    func test_short_fast_ended_by_meal_shows_no_summary() {
        let store = FastingStore(defaults: defaults)
        store.start(at: Date().addingTimeInterval(-5 * 60))
        store.noteMealLogged(kcal: 500, loggedFor: Date())
        XCTAssertNil(store.active)
        XCTAssertNil(store.justEnded, "a 5-minute fast is a mis-tap, not something to celebrate")
    }
}
