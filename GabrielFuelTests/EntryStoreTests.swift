import XCTest
import SwiftData
@testable import GabrielFuel

/// Tests for the entry-CRUD helpers backing the weight edit/delete and water undo
/// features (2026-06-01). Covers the same-day upsert rule (fixes the duplicate
/// weight-entry bug) and the water day-filtering used by the undo list.
final class EntryStoreTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema([FoodItem.self, LogEntry.self, WeightEntry.self,
                             UserSettings.self, Recipe.self, RecipeIngredient.self,
                             WaterEntry.self, WeeklyCheckin.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        return ModelContext(container)
    }

    // MARK: - WeightEntryStore.sameDayEntry

    func test_sameDayEntry_findsEntryLoggedSameDay() {
        let today = Date()
        let e = WeightEntry(weight: 80, date: today)
        let found = WeightEntryStore.sameDayEntry(in: [e], on: today)
        XCTAssertEqual(found?.id, e.id)
    }

    func test_sameDayEntry_nilWhenNoEntryThatDay() {
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let e = WeightEntry(weight: 80, date: yesterday)
        XCTAssertNil(WeightEntryStore.sameDayEntry(in: [e], on: today))
    }

    func test_sameDayEntry_ignoresTimeOfDay() {
        let cal = Calendar.current
        let morning = cal.date(bySettingHour: 7, minute: 0, second: 0, of: Date())!
        let evening = cal.date(bySettingHour: 22, minute: 30, second: 0, of: Date())!
        let e = WeightEntry(weight: 80, date: morning)
        XCTAssertNotNil(WeightEntryStore.sameDayEntry(in: [e], on: evening),
                        "an entry and a save later the same day must match regardless of time")
    }

    // MARK: - WeightEntryStore.upsert

    func test_upsert_updatesSameDayEntryInsteadOfDuplicating() throws {
        let ctx = try makeContext()
        let today = Date()
        let existing = WeightEntry(weight: 80, date: today)
        ctx.insert(existing)
        let all = try ctx.fetch(FetchDescriptor<WeightEntry>())

        let result = WeightEntryStore.upsert(weight: 84.2, note: "test", date: today,
                                             in: ctx, existing: all)

        XCTAssertTrue(result.didUpdate, "saving on a day that already has an entry must update it")
        XCTAssertEqual(result.entry.id, existing.id)
        let after = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(after.count, 1, "same-day save must update, not duplicate")
        XCTAssertEqual(after.first?.weight ?? 0, 84.2, accuracy: 0.001)
        XCTAssertEqual(after.first?.note, "test")
    }

    func test_upsert_insertsWhenNoEntryThatDay() throws {
        let ctx = try makeContext()
        let today = Date()
        let all = try ctx.fetch(FetchDescriptor<WeightEntry>())
        let result = WeightEntryStore.upsert(weight: 79.5, note: nil, date: today,
                                             in: ctx, existing: all)
        XCTAssertFalse(result.didUpdate)
        let after = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(after.first?.weight ?? 0, 79.5, accuracy: 0.001)
    }

    func test_upsert_differentDayDoesNotClobber() throws {
        let ctx = try makeContext()
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        ctx.insert(WeightEntry(weight: 80, date: yesterday))
        let all = try ctx.fetch(FetchDescriptor<WeightEntry>())
        _ = WeightEntryStore.upsert(weight: 81, note: nil, date: today, in: ctx, existing: all)
        let after = try ctx.fetch(FetchDescriptor<WeightEntry>())
        XCTAssertEqual(after.count, 2, "a new day must create a separate entry")
    }

    // MARK: - WaterEntryStore

    func test_waterEntries_onDate_filtersByDay() {
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let a = WaterEntry(amountMl: 200, date: today)
        let b = WaterEntry(amountMl: 500, date: today)
        let c = WaterEntry(amountMl: 300, date: yesterday)
        let todays = WaterEntryStore.entries(on: today, in: [a, b, c])
        XCTAssertEqual(todays.count, 2)
        XCTAssertEqual(WaterEntryStore.total(on: today, in: [a, b, c]), 700)
    }

    func test_waterTotal_zeroWhenNoEntries() {
        XCTAssertEqual(WaterEntryStore.total(on: Date(), in: []), 0)
    }
}

/// Regression: deleting a Health-imported weigh-in in the app used to be undone
/// on the next foreground pass, because the import only skipped days that still
/// had a local entry.
final class HealthWeightImportTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suite = "HealthWeightImportTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func day(_ offset: Int, hour: Int = 7) -> Date {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: Date()))!
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: base)!
    }

    func test_deletedWeighIn_isNotReimported() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        let health = [HealthWeightSample(weight: 82.4, date: day(-1))]

        XCTAssertEqual(WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed).count, 1,
                       "an unknown Health weigh-in on an empty day imports")

        // User deletes the imported row → the day is empty again.
        dismissed.dismiss(weight: 82.4, on: day(-1))
        XCTAssertTrue(WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed).isEmpty,
                      "the deleted weigh-in must not come back on the next import")
    }

    func test_newMeasurementOnDismissedDay_stillImports() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        dismissed.dismiss(weight: 82.4, on: day(-1))
        let health = [HealthWeightSample(weight: 82.4, date: day(-1, hour: 7)),
                      HealthWeightSample(weight: 81.9, date: day(-1, hour: 20))]
        let imports = WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed)
        XCTAssertEqual(imports.map(\.weight), [81.9], "a different, newer weigh-in that day is real new data")
    }

    func test_dismissedLatestSample_doesNotFallBackToOlderSameDaySample() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        dismissed.dismiss(weight: 81.9, on: day(-1))
        let health = [HealthWeightSample(weight: 82.4, date: day(-1, hour: 7)),
                      HealthWeightSample(weight: 81.9, date: day(-1, hour: 20))]
        XCTAssertTrue(WeightEntryStore.healthKitImports(from: health, localDays: [], dismissed: dismissed).isEmpty,
                      "deleting the day's weight must not resurrect the morning sample in its place")
    }

    func test_import_skipsLocallyCoveredDays_andKeepsNewestPerDay() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        let cal = Calendar.current
        let health = [HealthWeightSample(weight: 80.0, date: day(-2)),
                      HealthWeightSample(weight: 81.0, date: day(-1, hour: 7)),
                      HealthWeightSample(weight: 80.6, date: day(-1, hour: 21))]
        let imports = WeightEntryStore.healthKitImports(
            from: health, localDays: [cal.startOfDay(for: day(-2))], dismissed: dismissed
        )
        XCTAssertEqual(imports.map(\.weight), [80.6])
    }

    func test_dismissals_olderThanRetention_arePruned() {
        let dismissed = DismissedHealthWeights(defaults: defaults)
        dismissed.dismiss(weight: 90, on: day(-40))
        dismissed.dismiss(weight: 82, on: day(-1))   // write triggers pruning
        XCTAssertFalse(dismissed.contains(weight: 90, on: day(-40)))
        XCTAssertTrue(dismissed.contains(weight: 82, on: day(-1)))
    }
}

/// Regression: HomeViewModel captured "today" once, so an app left open
/// overnight kept logging the next morning's meals onto yesterday.
final class HomeViewModelDayRolloverTests: XCTestCase {

    private func date(_ dayOffset: Int, hour: Int) -> Date {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date()))!
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: base)!
    }

    func test_viewingToday_followsCalendarAfterMidnight() {
        let vm = HomeViewModel(now: date(-1, hour: 23))
        vm.syncWithCurrentDay(now: date(0, hour: 7))
        XCTAssertTrue(Calendar.current.isDate(vm.selectedDate, inSameDayAs: date(0, hour: 7)),
                      "a Home left on 'today' must roll over to the new day")
    }

    func test_browsedPastDay_isKeptAfterMidnight() {
        let vm = HomeViewModel(now: date(-1, hour: 23))
        vm.previousDay()   // user deliberately looks at the day before
        let browsed = vm.selectedDate
        vm.syncWithCurrentDay(now: date(0, hour: 7))
        XCTAssertEqual(vm.selectedDate, browsed)
    }

    func test_sameDay_sync_isNoOp() {
        let vm = HomeViewModel(now: date(0, hour: 7))
        let before = vm.selectedDate
        vm.syncWithCurrentDay(now: date(0, hour: 22))
        XCTAssertEqual(vm.selectedDate, before)
    }

    func test_rollsOverAgain_onFollowingMidnight() {
        let vm = HomeViewModel(now: date(-2, hour: 23))
        vm.syncWithCurrentDay(now: date(-1, hour: 8))
        vm.syncWithCurrentDay(now: date(0, hour: 8))
        XCTAssertTrue(Calendar.current.isDate(vm.selectedDate, inSameDayAs: date(0, hour: 8)))
    }
}
