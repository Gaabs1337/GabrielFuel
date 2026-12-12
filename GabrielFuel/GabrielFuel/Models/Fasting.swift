import Foundation
import Observation
import UserNotifications
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - Plans and phases

/// A fasting rhythm: fasting hours out of 24 (16 → "16:8").
struct FastingPlan: Hashable, Identifiable {
    let hours: Int
    var id: Int { hours }

    var label: String { hours >= 23 ? "OMAD" : "\(hours):\(24 - hours)" }
    var subtitle: String {
        switch hours {
        case ..<14: return "Sanfter Einstieg"
        case 14..<16: return "Leicht"
        case 16: return "Der Klassiker"
        case 17...18: return "Fortgeschritten"
        case 19...20: return "Krieger"
        default: return "Eine Mahlzeit am Tag"
        }
    }

    static let presets: [FastingPlan] = [13, 14, 16, 18, 20, 23].map(FastingPlan.init(hours:))
    static let standard = FastingPlan(hours: 16)
}

/// What typically happens in the body after a given number of fasting hours.
/// Deliberately worded as typical ranges: individual timing varies a lot.
struct FastingPhase: Identifiable, Equatable {
    let startHour: Double
    let emoji: String
    let title: String
    let detail: String
    var id: Double { startHour }

    static let all: [FastingPhase] = [
        FastingPhase(startHour: 0, emoji: "🍽️", title: "Verdauung",
                     detail: "Dein Körper verarbeitet die letzte Mahlzeit, der Blutzucker ist erhöht."),
        FastingPhase(startHour: 4, emoji: "🩸", title: "Blutzucker sinkt",
                     detail: "Insulin fällt, der Körper greift auf gespeicherte Kohlenhydrate zurück."),
        FastingPhase(startHour: 12, emoji: "🔥", title: "Fettverbrennung",
                     detail: "Die Kohlenhydratspeicher leeren sich, Fett wird zur Hauptenergiequelle."),
        FastingPhase(startHour: 16, emoji: "⚡️", title: "Ketose beginnt",
                     detail: "Die Leber bildet vermehrt Ketone als Energie für Gehirn und Muskeln."),
        FastingPhase(startHour: 24, emoji: "✨", title: "Autophagie",
                     detail: "Zellen bauen verstärkt alte Bestandteile ab und erneuern sich."),
    ]

    static func current(hours: Double) -> FastingPhase {
        all.last { hours >= $0.startHour } ?? all[0]
    }

    static func next(after hours: Double) -> FastingPhase? {
        all.first { $0.startHour > hours }
    }
}

// MARK: - Sessions

struct FastingSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date?
    var goalHours: Double

    var goalEnd: Date { start.addingTimeInterval(goalHours * 3600) }
    func elapsed(at now: Date = Date()) -> TimeInterval { max(0, (end ?? now).timeIntervalSince(start)) }
    func hours(at now: Date = Date()) -> Double { elapsed(at: now) / 3600 }
    func progress(at now: Date = Date()) -> Double { goalHours > 0 ? hours(at: now) / goalHours : 0 }
    var reachedGoal: Bool { end.map { $0 >= goalEnd } ?? false }
}

// `FastingWidgetSnapshot` and `FastingActivityAttributes` live in `SharedContracts.swift`.

// MARK: - Store

/// Owns the active fast and the history. Persisted as JSON in the App Group so
/// the widget and Live Activity read the same state without a SwiftData schema
/// change. Also drives the goal notification and the Live Activity.
@MainActor
@Observable
final class FastingStore {
    static let shared = FastingStore()

    nonisolated static let appGroup = AppGroupConfig.identifier
    nonisolated static let stateKey = AppGroupConfig.fastingStateKey
    static let widgetKey = AppGroupConfig.fastingWidgetKey
    static let goalNotificationId = "GabrielFuel.fastingGoal"
    static let almostNotificationId = "GabrielFuel.fastingAlmost"
    /// Logged food at or above this breaks a fast; black coffee or tea does not.
    static let breakingKcal: Double = 50

    private struct State: Codable {
        var active: FastingSession?
        var history: [FastingSession] = []
        var planHours: Int = FastingPlan.standard.hours
    }

    private(set) var active: FastingSession?
    private(set) var history: [FastingSession] = []
    private(set) var plan: FastingPlan = .standard
    /// The fast that just ended by logging food — Home shows a short summary.
    private(set) var justEnded: FastingSession?

    private let defaults: UserDefaults
    private var notificationTask: Task<Void, Never>?

    init(defaults: UserDefaults? = UserDefaults(suiteName: FastingStore.appGroup)) {
        self.defaults = defaults ?? .standard
        #if DEBUG
        // UI tests start from a clean slate; the App Group outlives the in-memory store.
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTestReset") || args.contains("-uiTestFreshInstall") || args.contains("-uiTestTargetReached") {
            self.defaults.removeObject(forKey: Self.stateKey)
            self.defaults.removeObject(forKey: Self.widgetKey)
        }
        #endif
        readState()
    }

    /// True when `data` is a fasting state this build can read and satisfies
    /// range invariants (`goalHours > 0` so widget timer ranges never trap).
    nonisolated static func isValidState(_ data: Data) -> Bool {
        guard let state = try? JSONDecoder().decode(State.self, from: data) else { return false }
        guard state.planHours >= 1 && state.planHours <= 72 else { return false }
        if let active = state.active, !(active.goalHours.isFinite && active.goalHours > 0) {
            return false
        }
        return state.history.allSatisfy { $0.goalHours.isFinite && $0.goalHours > 0 }
    }

    private func readState() {
        if let data = defaults.data(forKey: Self.stateKey),
           let state = try? JSONDecoder().decode(State.self, from: data) {
            let safePlanHours = max(1, min(state.planHours, 72))
            plan = FastingPlan(hours: safePlanHours)
            if var loadedActive = state.active {
                if !(loadedActive.goalHours.isFinite && loadedActive.goalHours > 0) {
                    loadedActive.goalHours = Double(safePlanHours)
                }
                active = loadedActive
            } else {
                active = nil
            }
            history = state.history.filter { $0.goalHours.isFinite && $0.goalHours > 0 }
        } else {
            active = nil
            history = []
            plan = .standard
        }
    }

    /// After a backup restore rewrote the stored JSON.
    func reloadFromStorage() {
        readState()
        justEnded = nil
        syncSideEffects()
    }

    /// Clears all fasting state, history, notifications, widget snapshot, and Live Activity.
    func resetAll() {
        active = nil
        history = []
        plan = .standard
        justEnded = nil
        defaults.removeObject(forKey: Self.stateKey)
        defaults.removeObject(forKey: Self.widgetKey)
        syncSideEffects()
    }

    // MARK: Actions

    func start(at date: Date = Date()) {
        let start = min(date, Date())
        active = FastingSession(start: start, goalHours: Double(plan.hours))
        justEnded = nil
        persist()
        syncSideEffects()
    }

    /// Ends the active fast and files it in the history.
    @discardableResult
    func end(at date: Date = Date(), now: Date = Date()) -> FastingSession? {
        guard var session = active else { return nil }
        session.end = max(session.start, min(date, now))
        active = nil
        // Under 15 minutes is a mis-tap, not a fast.
        if session.elapsed() >= 15 * 60 {
            history.insert(session, at: 0)
            history = Array(history.prefix(400))
        }
        persist()
        syncSideEffects()
        return session
    }

    func cancel() {
        active = nil
        persist()
        syncSideEffects()
    }

    func updateActiveStart(_ date: Date) {
        guard var session = active else { return }
        session.start = min(date, Date())
        active = session
        persist()
        syncSideEffects()
    }

    func updateActiveGoal(hours: Int) {
        let clamped = max(1, min(hours, 72))
        plan = FastingPlan(hours: clamped)
        if var session = active {
            session.goalHours = Double(clamped)
            active = session
        }
        persist()
        syncSideEffects()
    }

    func delete(_ session: FastingSession) {
        history.removeAll { $0.id == session.id }
        persist()
    }

    /// Food logged now: a real meal (≥ 50 kcal) ends a running fast at that
    /// moment. Logs for other days or zero-calorie drinks leave it running.
    func noteMealLogged(kcal: Double, loggedFor day: Date, now: Date = Date()) {
        guard let session = active,
              kcal >= Self.breakingKcal,
              Calendar.current.isDate(day, inSameDayAs: now),
              now > session.start else { return }
        let ended = end(at: now, now: now)
        // Only a fast that counted (≥ 15 min, saved to history) gets a summary.
        justEnded = ended.flatMap { $0.elapsed() >= 15 * 60 ? $0 : nil }
    }

    func dismissJustEnded() { justEnded = nil }

    // MARK: Stats

    /// Consecutive days (ending today or yesterday) with a fast that reached its goal.
    func streak(now: Date = Date()) -> Int {
        let cal = Calendar.current
        let goalDays = Set(history.filter(\.reachedGoal).compactMap { $0.end.map { cal.startOfDay(for: $0) } })
        var day = cal.startOfDay(for: now)
        if !goalDays.contains(day) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while goalDays.contains(day) {
            count += 1
            guard let previous = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func recent(_ count: Int = 14) -> [FastingSession] { Array(history.prefix(count)) }

    var averageHours: Double? {
        let recent = recent(14)
        guard !recent.isEmpty else { return nil }
        return recent.reduce(0) { $0 + $1.hours() } / Double(recent.count)
    }

    var longestHours: Double? { history.map { $0.hours() }.max() }

    var goalRate: Double? {
        let recent = recent(14)
        guard !recent.isEmpty else { return nil }
        return Double(recent.filter(\.reachedGoal).count) / Double(recent.count)
    }

    // MARK: Persistence and side effects

    private func persist() {
        let state = State(active: active, history: history, planHours: plan.hours)
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: Self.stateKey) }
    }

    /// Re-applies notifications, widget snapshot and Live Activity to the
    /// current state. Idempotent, so it also runs on launch.
    func syncSideEffects() {
        updateWidgetSnapshot()
        notificationTask?.cancel()
        notificationTask = Task { await scheduleNotifications() }
        Task { await syncLiveActivityAsync() }
    }

    /// Awaits notifications and Live Activity updates so short-lived AppIntents
    /// finish before iOS suspends the background process.
    func syncSideEffectsAsync() async {
        updateWidgetSnapshot()
        notificationTask?.cancel()
        let task = Task { await scheduleNotifications() }
        notificationTask = task
        await task.value
        await syncLiveActivityAsync()
    }

    private func updateWidgetSnapshot() {
        let snapshot = FastingWidgetSnapshot(start: active?.start, goalEnd: active?.goalEnd, planLabel: plan.label)
        if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: Self.widgetKey) }
        WidgetCenter.shared.reloadTimelines(ofKind: "GabrielFuelFastingWidget")
    }

    private func scheduleNotifications() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.goalNotificationId, Self.almostNotificationId])
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        guard !Task.isCancelled, let session = active else { return }

        func add(id: String, at date: Date, title: String, body: String) async {
            let interval = date.timeIntervalSinceNow
            // UNTimeIntervalNotificationTrigger throws an Obj-C exception if interval <= 0.
            guard !Task.isCancelled, interval >= 1 else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        let hours = Int(session.goalHours)
        await add(id: Self.almostNotificationId, at: session.goalEnd.addingTimeInterval(-3600),
                  title: "Noch 1 Stunde ⏳", body: "Gleich hast du deine \(hours) Stunden Fasten geschafft.")
        await add(id: Self.goalNotificationId, at: session.goalEnd,
                  title: "\(hours) Stunden geschafft 🎉",
                  body: "Dein Fastenziel ist erreicht. Weiterfasten oder mit deiner ersten Mahlzeit beenden.")
    }

    private func syncLiveActivityAsync() async {
        #if canImport(ActivityKit)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let running = Activity<FastingActivityAttributes>.activities
        if let session = active {
            let state = FastingActivityAttributes.ContentState(start: session.start, goalEnd: session.goalEnd)
            let content = ActivityContent(state: state, staleDate: session.goalEnd.addingTimeInterval(12 * 3600))
            let matching = running.first {
                $0.activityState == .active && $0.attributes.planLabel == plan.label
            }
            if let current = matching {
                await current.update(content)
                for extra in running where extra.id != current.id {
                    await extra.end(nil, dismissalPolicy: .immediate)
                }
            } else {
                for stale in running {
                    await stale.end(nil, dismissalPolicy: .immediate)
                }
                _ = try? Activity.request(
                    attributes: FastingActivityAttributes(planLabel: plan.label),
                    content: content
                )
            }
        } else {
            for activity in running { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }
}
