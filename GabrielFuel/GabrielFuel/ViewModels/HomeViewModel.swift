import Foundation
import SwiftData
import UIKit

/// Drives the HomeView — owns the selected calendar day and exposes
/// helpers for filtering entries and triggering haptic feedback.
/// Uses the iOS 17 `@Observable` macro so views re-render only on the
/// properties they actually read.
@Observable
class HomeViewModel {
    var selectedDate: Date
    /// The calendar day that counted as "today" when the view model last checked.
    private var knownToday: Date
    /// Last moment a meal row was swiped; non-observed so 5Hz gesture updates don't
    /// trigger full-screen SwiftUI body invalidations while dragging.
    @ObservationIgnored var lastRowSwipeAt: Date = .distantPast

    init(now: Date = Date()) {
        let today = Calendar.current.startOfDay(for: now)
        selectedDate = today
        knownToday = today
    }

    /// Call when the app returns to the foreground or the clock jumps (midnight,
    /// timezone change). If the user was looking at the old "today", follow the
    /// calendar to the new day — otherwise an app left open overnight kept logging
    /// the next morning's meals onto yesterday. A deliberately browsed past day is
    /// left alone.
    func syncWithCurrentDay(now: Date = Date()) {
        let today = Calendar.current.startOfDay(for: now)
        guard today != knownToday else { return }
        if DateHelper.isSameDay(selectedDate, knownToday) {
            selectedDate = today
        }
        knownToday = today
    }

    func nextDay() {
        selectedDate = DateHelper.addDays(1, to: selectedDate)
    }

    func previousDay() {
        selectedDate = DateHelper.addDays(-1, to: selectedDate)
    }

    func goToToday() {
        selectedDate = Calendar.current.startOfDay(for: Date())
    }

    func isToday() -> Bool {
        Calendar.current.startOfDay(for: selectedDate) >= Calendar.current.startOfDay(for: Date())
    }

    /// Filters a flat list of entries down to those matching `mealType` on `selectedDate`.
    func entries(for mealType: MealType, from allEntries: [LogEntry]) -> [LogEntry] {
        allEntries.filter {
            $0.mealType == mealType && DateHelper.isSameDay($0.date, selectedDate)
        }
    }

    func totalCalories(from entries: [LogEntry]) -> Double {
        NutritionCalculator.totalCalories(from: entries)
    }

    func totalProtein(from entries: [LogEntry]) -> Double {
        NutritionCalculator.totalProtein(from: entries)
    }

    func totalCarbs(from entries: [LogEntry]) -> Double {
        NutritionCalculator.totalCarbs(from: entries)
    }

    func totalFat(from entries: [LogEntry]) -> Double {
        NutritionCalculator.totalFat(from: entries)
    }

    /// Returns a value in [0, 1] clamped for the calorie ring animation.
    func calorieProgress(entries: [LogEntry], goal: Double) -> Double {
        guard goal > 0 else { return 0 }
        return min(totalCalories(from: entries) / goal, 1.0)
    }

    func triggerSuccessHaptic() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }

    func triggerImpactHaptic() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
    }
}
