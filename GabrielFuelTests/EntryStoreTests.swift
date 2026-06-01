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
