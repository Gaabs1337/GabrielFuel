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
        XCTAssertTrue(recap!.body.contains("Ø \(1_800.formatted()) kcal"), recap!.body)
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

    func test_updateActiveGoal_persistsPlanSelectionWhenIdle() {
        let store = FastingStore(defaults: defaults)
        store.updateActiveGoal(hours: 20)
        let relaunched = FastingStore(defaults: defaults)
        XCTAssertEqual(relaunched.plan.hours, 20)
        XCTAssertEqual(relaunched.plan.label, "20:4")
    }

    func test_isValidState_rejectsNonPositiveGoalHours() {
        let invalid = Data(#"{"active":{"id":"00000000-0000-0000-0000-000000000001","start":0,"goalHours":0},"history":[],"planHours":16}"#.utf8)
        XCTAssertFalse(FastingStore.isValidState(invalid))
        let invalidPlan = Data(#"{"history":[],"planHours":0}"#.utf8)
        XCTAssertFalse(FastingStore.isValidState(invalidPlan))
    }

    func test_resetAll_wipesActiveAndHistory() {
        let store = FastingStore(defaults: defaults)
        store.start(at: Date().addingTimeInterval(-17 * 3600))
        store.end()
        store.start(at: Date().addingTimeInterval(-2 * 3600))
        store.resetAll()
        XCTAssertNil(store.active)
        XCTAssertTrue(store.history.isEmpty)
        let relaunched = FastingStore(defaults: defaults)
        XCTAssertNil(relaunched.active)
        XCTAssertTrue(relaunched.history.isEmpty)
    }
}

// MARK: - Audit improvement regressions

final class AuditImprovementRegressionTests: XCTestCase {
    func test_csvExporter_escapesQuotesAndNeutralizesFormulas() {
        let entry = LogEntry(
            foodName: #"Haferflocken "Kernig""#,
            servings: 80,
            servingLabel: "g",
            calories: 296,
            mealType: .breakfast
        )
        let csv = CSVExporter.exportLogEntries([entry])
        XCTAssertTrue(csv.contains("\"\"Kernig\"\""), "Embedded quotes must be doubled per RFC 4180")
        XCTAssertTrue(csv.contains(",\"g\","), "Serving unit column must be exported")

        let weight = WeightEntry(weight: 78.4, date: Date(), note: "=SUM(A1:A2)")
        let wCsv = CSVExporter.exportWeightEntries([weight])
        XCTAssertTrue(wCsv.contains("\"'=SUM(A1:A2)\""), "Formula prefixes must be neutralized")
    }

    func test_servingOption_namedOneGramIsNotBaseUnit() {
        XCTAssertFalse(ServingOption(name: "Tablette", gramEquivalent: 1).isBaseUnit)
        XCTAssertTrue(ServingOption(name: "g", gramEquivalent: 1).isBaseUnit)
        XCTAssertTrue(ServingOption(name: "ml", gramEquivalent: 1).isBaseUnit)
    }

    func test_parseServing_supportsLitersCentilitersDecilitersAndMilliliterWord() {
        let halfLiter = PortionSource.parseServing("0,5 l")
        XCTAssertEqual(halfLiter.baseUnit, "ml")
        XCTAssertEqual(halfLiter.grams ?? 0, 500, accuracy: 0.01)

        let can = PortionSource.parseServing("33 cl")
        XCTAssertEqual(can.baseUnit, "ml")
        XCTAssertEqual(can.grams ?? 0, 330, accuracy: 0.01)

        let dl = PortionSource.parseServing("2 dl")
        XCTAssertEqual(dl.baseUnit, "ml")
        XCTAssertEqual(dl.grams ?? 0, 200, accuracy: 0.01)

        let word = PortionSource.parseServing("250 milliliter")
        XCTAssertEqual(word.baseUnit, "ml")
        XCTAssertEqual(word.grams ?? 0, 250, accuracy: 0.01)
    }

    func test_nutritionLabelParser_preservesValidNineValuesAndZeroKcal() {
        let r = NutritionLabelParser.parse(rows: [
            "Energie 0 kJ / 0 kcal",
            "Fett 0 g",
            "Kohlenhydrate 49",
            "davon Zucker 19 g",
            "Eiweiß 1,9",
        ])
        XCTAssertEqual(r.calories, 0)
        XCTAssertEqual(r.carbs, 49)
        XCTAssertEqual(r.protein, 1.9)
    }

    func test_foodTextNormalizer_eierMatchesEi_andRankerScoresTokenPrefixes() {
        XCTAssertEqual(FoodTextNormalizer.matchKey("Eier"), "ei")
        let prefixCandidate = RankableCandidate(
            name: "Milfina Protein Kaffee", source: .off,
            isFavorite: false, isRecent: false, novaGroup: nil,
            isGenericCategory: false, uniqueScansN: 10, completeness: nil, isDACH: true
        )
        let score = FoodSearchRanker.score(query: "prot kaf", candidate: prefixCandidate)
        XCTAssertGreaterThan(score, 300, "Multi-token prefix match should outrank weak jaccard fallback")
    }

    func test_statsViewModel_streakContinuesFromYesterdayBeforeFirstMorningLog() {
        let vm = StatsViewModel()
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: Date()))!
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: cal.startOfDay(for: Date()))!
        let entries = [
            LogEntry(foodName: "A", calories: 500, mealType: .lunch, date: yesterday),
            LogEntry(foodName: "B", calories: 600, mealType: .dinner, date: twoDaysAgo),
        ]
        XCTAssertEqual(vm.streak(entries: entries), 2)
    }

    func test_weeklyRecap_formatsKilojoulesWhenEnabled() {
        let sunday = Calendar.current.date(from: DateComponents(year: 2025, month: 11, day: 16, hour: 12))!
        let entry = LogEntry(foodName: "x", calories: 2_000, mealType: .lunch, date: sunday)
        let recap = WeeklyRecap.make(entries: [entry], weighings: [], goal: 2_000, useKJ: true, now: sunday)
        XCTAssertNotNil(recap)
        XCTAssertTrue(recap!.body.contains("kJ"), recap!.body)
    }

    func test_waterOutboxStore_atomicFilesPreserveConcurrentArrivals() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("WaterOutboxTest-\(UUID().uuidString)", isDirectory: true)
        let suite = "WaterOutboxTest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: dir)
            defaults.removePersistentDomain(forName: suite)
        }

        let store = WaterOutboxStore(directoryURL: dir, defaults: defaults)
        let first = store.append(ml: 250, at: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertNotNil(first)

        let batch1 = store.readPending()
        XCTAssertEqual(batch1.entries.count, 1)
        XCTAssertEqual(batch1.entries.first?.ml, 250)

        // Simulate a concurrent widget tap arriving BEFORE batch1 finishes committing.
        let second = store.append(ml: 500, at: Date(timeIntervalSince1970: 1_700_000_005))
        XCTAssertNotNil(second)

        store.removeCommitted(batch1)

        // Only the committed first file is removed; the concurrent second tap stays intact.
        let batch2 = store.readPending()
        XCTAssertEqual(batch2.entries.count, 1)
        XCTAssertEqual(batch2.entries.first?.ml, 500)

        store.removeCommitted(batch2)
        XCTAssertTrue(store.readPending().entries.isEmpty)
    }

    func test_waterOutboxStore_drainsLegacyUserDefaultsAndBumpsSnapshot() throws {
        let suite = "WaterOutboxLegacyTest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        // Legacy payload without `id` field
        let legacyJSON = Data(#"[{"timestamp":1700000000,"ml":330}]"#.utf8)
        defaults.set(legacyJSON, forKey: AppGroupConfig.legacyWaterOutboxKey)

        let store = WaterOutboxStore(directoryURL: nil, defaults: defaults)
        let batch = store.readPending()
        XCTAssertEqual(batch.entries.count, 1)
        XCTAssertEqual(batch.entries.first?.ml, 330)

        store.removeCommitted(batch)
        XCTAssertTrue(store.readPending().entries.isEmpty)

        // Optimistic snapshot bump
        let todayStart = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let snap = FuelWidgetSnapshot(dayStart: todayStart, consumed: 500, goal: 2000, protein: 40, carbs: 50, fat: 15, waterMl: 500, waterGoalMl: 2000)
        defaults.set(try JSONEncoder().encode(snap), forKey: AppGroupConfig.fuelSnapshotKey)
        store.bumpFuelSnapshot(addingMl: 250)
        let updated = try JSONDecoder().decode(FuelWidgetSnapshot.self, from: defaults.data(forKey: AppGroupConfig.fuelSnapshotKey)!)
        XCTAssertEqual(updated.waterMl, 750)
    }
}
