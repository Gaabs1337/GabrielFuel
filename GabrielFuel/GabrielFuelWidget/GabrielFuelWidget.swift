//
//  GabrielFuelWidget.swift
//  GabrielFuelWidget
//
//  Home-screen + Lock-Screen widget: today's calorie ring, remaining kcal,
//  macros. Reads a snapshot the app publishes into the shared App Group.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Shared data contract
// `FuelWidgetSnapshot` and `StepsWidgetSnapshot` live in `SharedContracts.swift`.

enum FuelStore {
    static let appGroup = AppGroupConfig.identifier
    static let key = AppGroupConfig.fuelSnapshotKey

    /// Reads the latest snapshot, normalising for a rolled-over day: consumed +
    /// macros reset to 0 while the goal persists, so the widget is correct even
    /// before the app has run on the new day.
    static func current(now: Date = Date()) -> FuelWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroup),
              let data = defaults.data(forKey: key),
              var snap = try? JSONDecoder().decode(FuelWidgetSnapshot.self, from: data)
        else { return nil }
        let snapDate = Date(timeIntervalSince1970: snap.dayStart)
        if !Calendar.current.isDate(snapDate, inSameDayAs: now) {
            snap.consumed = 0
            snap.protein = 0
            snap.carbs = 0
            snap.fat = 0
            snap.waterMl = 0
        }
        return snap
    }
}

// MARK: - Timeline

struct FuelEntry: TimelineEntry {
    let date: Date
    let snapshot: FuelWidgetSnapshot?
}

struct Provider: TimelineProvider {
    private var sample: FuelWidgetSnapshot {
        FuelWidgetSnapshot(dayStart: 0, consumed: 1561, goal: 2200, protein: 138, carbs: 132, fat: 52,
                           waterMl: 750, proteinGoal: 165, carbsGoal: 240, fatGoal: 75)
    }

    func placeholder(in context: Context) -> FuelEntry {
        FuelEntry(date: Date(), snapshot: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (FuelEntry) -> Void) {
        completion(FuelEntry(date: Date(), snapshot: FuelStore.current() ?? sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FuelEntry>) -> Void) {
        let now = Date()
        let currentSnap = FuelStore.current(now: now)
        let entry = FuelEntry(date: now, snapshot: currentSnap)
        // Schedule a precomputed zeroed entry at midnight so the ring resets at
        // 00:00:00 sharp even if WidgetKit defers the background reload.
        let nextMidnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(3600)
        var entries = [entry]
        if var zeroed = currentSnap {
            zeroed.dayStart = nextMidnight.timeIntervalSince1970
            zeroed.consumed = 0
            zeroed.protein = 0
            zeroed.carbs = 0
            zeroed.fat = 0
            zeroed.waterMl = 0
            entries.append(FuelEntry(date: nextMidnight, snapshot: zeroed))
        }
        completion(Timeline(entries: entries, policy: .after(nextMidnight)))
    }
}

// MARK: - Palette (matches the app)

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}


// MARK: - Views

struct GabrielFuelWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    private var consumed: Double { entry.snapshot.map { $0.shown($0.consumed) } ?? 0 }
    private var unit: String { entry.snapshot?.energyUnit ?? "kcal" }
    private var goal: Double { entry.snapshot.map { $0.shown(max($0.goal, 0)) } ?? 0 }
    private var remaining: Int { Int((goal - consumed).rounded()) }
    private var progress: Double { goal > 0 ? min(max(consumed / goal, 0), 1) : 0 }
    private var over: Bool { goal > 0 && consumed > goal }

    private var isAccessory: Bool {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: return true
        default: return false
        }
    }

    private var data: CalorieWidgetData {
        CalorieWidgetData(
            consumed: consumed, goal: goal,
            protein: entry.snapshot?.protein ?? 0, carbs: entry.snapshot?.carbs ?? 0, fat: entry.snapshot?.fat ?? 0,
            proteinGoal: entry.snapshot?.proteinGoal, carbsGoal: entry.snapshot?.carbsGoal, fatGoal: entry.snapshot?.fatGoal,
            waterMl: entry.snapshot?.waterMl ?? 0,
            energyUnit: unit
        )
    }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if isAccessory {
                    Color.clear
                } else {
                    PremiumWidgetBackground(
                        mood: data.isOver ? .ember : .sea,
                        glowCenter: family == .systemMedium ? UnitPoint(x: 0.2, y: 0.5) : UnitPoint(x: 0.5, y: 0.42)
                    )
                }
            }
            .widgetURL(URL(string: "gabrielfuel://home"))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemMedium:        mediumView
        case .accessoryCircular:   circularView
        case .accessoryRectangular: rectangularView
        case .accessoryInline:     inlineView
        default:                   smallView
        }
    }

    // MARK: Home screen

    private var smallView: some View {
        CalorieSmallContent(data: data)
    }

    private var mediumView: some View {
        CalorieMediumContent(data: data) { actionRow }
    }

    /// Interactive row: one-tap water logging (AppIntent, runs without opening
    /// the app) + a deep link straight into the add-food sheet.
    private var actionRow: some View {
        HStack(spacing: 6) {
            Button(intent: LogWaterIntent()) {
                GlassChip(icon: "drop.fill", title: data.waterMl > 0 ? "\(data.waterMl) ml" : "+250 ml", tint: WidgetPalette.water)
            }
            .buttonStyle(.plain)
            Link(destination: URL(string: "gabrielfuel://add")!) {
                GlassChip(icon: "plus", title: "Loggen", tint: WidgetPalette.seaGlass)
            }
        }
    }

    // MARK: Lock-Screen (monochrome, tinted by the system)

    private var circularView: some View {
        Gauge(value: progress) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text("\(abs(remaining))")
                .minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Heute", systemImage: "flame.fill")
                .font(.system(size: 12, weight: .bold))
                .widgetAccentable()
            Text(goal > 0 ? "\(abs(remaining)) \(unit) \(remaining >= 0 ? "übrig" : "drüber")" : "Kein Ziel")
                .font(.system(size: 15, weight: .semibold))
            Gauge(value: progress) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
            Text("P \(Int(data.protein)) · C \(Int(data.carbs)) · F \(Int(data.fat)) g")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private var inlineView: some View {
        Label("\(abs(remaining)) \(unit) \(remaining >= 0 ? "übrig" : "drüber")",
              systemImage: "flame.fill")
    }
}

// MARK: - Widget

struct GabrielFuelWidget: Widget {
    let kind = "GabrielFuelWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            GabrielFuelWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Tagesziel")
        .description("Verbleibende Kalorien & Makros für heute.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryCircular, .accessoryRectangular, .accessoryInline
        ])
    }
}

#Preview(as: .systemMedium) {
    GabrielFuelWidget()
} timeline: {
    FuelEntry(date: .now, snapshot: FuelWidgetSnapshot(
        dayStart: Calendar.current.startOfDay(for: .now).timeIntervalSince1970,
        consumed: 1561, goal: 2200, protein: 138, carbs: 132, fat: 52))
}

// MARK: - Small steps widget

private struct StepsEntry: TimelineEntry {
    let date: Date
    let snapshot: StepsWidgetSnapshot?
    let isEnabled: Bool
}

private struct StepsProvider: TimelineProvider {
    private func isEnabled() -> Bool {
        UserDefaults(suiteName: FuelStore.appGroup)?.bool(forKey: "fuelStepsEnabled") ?? false
    }

    private func current(now: Date = Date()) -> StepsWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: FuelStore.appGroup),
              defaults.bool(forKey: "fuelStepsEnabled") else { return nil }
        if let data = defaults.data(forKey: "fuelStepsSnapshot"),
           let snapshot = try? JSONDecoder().decode(StepsWidgetSnapshot.self, from: data),
           Calendar.current.isDate(Date(timeIntervalSince1970: snapshot.dayStart), inSameDayAs: now) {
            return snapshot
        }
        // Health is connected, just no samples yet today (e.g. right after midnight):
        // show 0 steps instead of falsely prompting to connect Apple Health.
        return StepsWidgetSnapshot(
            dayStart: Calendar.current.startOfDay(for: now).timeIntervalSince1970,
            count: 0,
            updatedAt: now.timeIntervalSince1970
        )
    }

    func placeholder(in context: Context) -> StepsEntry {
        StepsEntry(
            date: .now,
            snapshot: StepsWidgetSnapshot(
                dayStart: Calendar.current.startOfDay(for: .now).timeIntervalSince1970,
                count: 6_842, updatedAt: Date().timeIntervalSince1970
            ),
            isEnabled: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (StepsEntry) -> Void) {
        let enabled = isEnabled()
        completion(StepsEntry(date: .now, snapshot: enabled ? current() : nil, isEnabled: enabled))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StepsEntry>) -> Void) {
        let now = Date()
        let enabled = isEnabled()
        let nextMidnight = Calendar.current.nextDate(
            after: now, matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(3600)
        let nextRefresh = min(now.addingTimeInterval(3600), nextMidnight)
        var entries = [StepsEntry(date: now, snapshot: enabled ? current(now: now) : nil, isEnabled: enabled)]
        if enabled {
            entries.append(StepsEntry(
                date: nextMidnight,
                snapshot: StepsWidgetSnapshot(
                    dayStart: nextMidnight.timeIntervalSince1970,
                    count: 0,
                    updatedAt: nextMidnight.timeIntervalSince1970
                ),
                isEnabled: true
            ))
        }
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }
}

private struct StepsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StepsEntry

    private var url: URL? {
        // Without Health enabled the hint says to connect Health, so open Settings; otherwise Home.
        URL(string: !entry.isEnabled ? "gabrielfuel://steps" : "gabrielfuel://home")
    }

    var body: some View {
        if family == .accessoryCircular {
            lockScreenSquare
        } else {
            homeScreenTile
        }
    }

    /// Lock screen: a rounded square in the circular slot. The system renders it
    /// monochrome/vibrant, so shape and accent carry the look instead of colour.
    private var lockScreenSquare: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(.white.opacity(0.18))
            VStack(spacing: 1) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 14, weight: .semibold))
                    .widgetAccentable()
                Text(entry.snapshot.map { $0.count.formatted(.number.grouping(.automatic)) } ?? "–")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .padding(.horizontal, 5)
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.snapshot.map { "\($0.count) Schritte heute" } ?? "Schritte: Apple Health verbinden")
    }

    private var homeScreenTile: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Heute")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.83))
                Spacer()
                Image(systemName: "figure.walk")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(hex: 0x73E2BC))
                    .frame(width: 31, height: 31)
                    .background(.white.opacity(0.09), in: Circle())
            }
            Spacer(minLength: 6)
            if let snapshot = entry.snapshot {
                Text(snapshot.count.formatted(.number.grouping(.automatic)))
                    .font(.system(size: 41, weight: .bold, design: .rounded))
                    .tracking(-1.6)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.58)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                Text("Schritte")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.70))
                Spacer(minLength: 5)
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(hex: 0x73E2BC))
                        .frame(width: 5, height: 5)
                    Text("Stand \(Date(timeIntervalSince1970: snapshot.updatedAt).formatted(.dateTime.hour().minute()))")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.62))
                }
            } else {
                Text("Schritte")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("App öffnen und Apple Health verbinden")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.70))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            PremiumWidgetBackground(mood: .sea, glowCenter: UnitPoint(x: 0.85, y: 0.15))
        }
        .widgetURL(url)
    }
}

struct GabrielFuelStepsWidget: Widget {
    let kind = "GabrielFuelStepsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StepsProvider()) { entry in
            StepsWidgetView(entry: entry)
        }
        .configurationDisplayName("Schritte heute")
        .description("Deine heutigen Schritte aus Apple Health auf einen Blick.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}
