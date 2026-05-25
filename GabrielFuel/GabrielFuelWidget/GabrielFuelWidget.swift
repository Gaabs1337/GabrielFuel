//
//  GabrielFuelWidget.swift
//  GabrielFuelWidget
//
//  Home-screen widget: today's calorie ring + remaining kcal + macros.
//  Reads a snapshot the app publishes into the shared App Group container.
//

import WidgetKit
import SwiftUI

// MARK: - Shared data contract

/// KEEP IN SYNC with FuelWidgetSnapshot in the app (HomeView.swift). Separate
/// target → can't share the type without extra build-membership wiring.
struct FuelWidgetSnapshot: Codable {
    var dayStart: Double   // startOfDay(today) as timeIntervalSince1970
    var consumed: Double
    var goal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
}

private enum FuelStore {
    static let appGroup = "group.com.gabrielfuel.app"
    static let key = "fuelWidgetSnapshot"

    /// Reads the latest snapshot, normalising for a rolled-over day: consumed +
    /// macros reset to 0 while the goal persists, so the widget is correct even
    /// before the app has run on the new day.
    static func current(now: Date = Date()) -> FuelWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroup),
              let data = defaults.data(forKey: key),
              var snap = try? JSONDecoder().decode(FuelWidgetSnapshot.self, from: data)
        else { return nil }
        let todayStart = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        if snap.dayStart != todayStart {
            snap.consumed = 0
            snap.protein = 0
            snap.carbs = 0
            snap.fat = 0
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
        FuelWidgetSnapshot(dayStart: 0, consumed: 1450, goal: 2100, protein: 95, carbs: 160, fat: 55)
    }

    func placeholder(in context: Context) -> FuelEntry {
        FuelEntry(date: Date(), snapshot: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (FuelEntry) -> Void) {
        completion(FuelEntry(date: Date(), snapshot: FuelStore.current() ?? sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FuelEntry>) -> Void) {
        let entry = FuelEntry(date: Date(), snapshot: FuelStore.current())
        // Refresh at the next midnight so a new day zeroes the ring even if the
        // app hasn't run; WidgetCenter reloads on every in-app change in between.
        let nextMidnight = Calendar.current.nextDate(
            after: Date(),
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextMidnight)))
    }
}

// MARK: - Views

private let fuelTeal = Color(red: 0.10, green: 0.70, blue: 0.61)

struct GabrielFuelWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    private var consumed: Double { entry.snapshot?.consumed ?? 0 }
    private var goal: Double { max(entry.snapshot?.goal ?? 0, 0) }
    private var remaining: Int { Int((goal - consumed).rounded()) }
    private var progress: Double { goal > 0 ? min(max(consumed / goal, 0), 1) : 0 }
    private var over: Bool { goal > 0 && consumed > goal }

    var body: some View {
        switch family {
        case .systemMedium: mediumView
        default: smallView
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(fuelTeal.opacity(0.18), lineWidth: 10)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(over ? Color.red : fuelTeal,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(abs(remaining))")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(remaining >= 0 ? "übrig" : "drüber")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    private var smallView: some View {
        VStack(spacing: 6) {
            ring
            Text(goal > 0 ? "\(Int(consumed.rounded())) / \(Int(goal)) kcal" : "Kein Ziel gesetzt")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var mediumView: some View {
        HStack(spacing: 16) {
            ring.frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 8) {
                Text("GabrielFuel")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(fuelTeal)
                if goal > 0 {
                    Text("\(Int(consumed.rounded())) von \(Int(goal)) kcal")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                }
                HStack(spacing: 14) {
                    macro("P", entry.snapshot?.protein ?? 0)
                    macro("KH", entry.snapshot?.carbs ?? 0)
                    macro("F", entry.snapshot?.fat ?? 0)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func macro(_ label: String, _ grams: Double) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
            Text("\(Int(grams.rounded()))g")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Widget

struct GabrielFuelWidget: Widget {
    let kind = "GabrielFuelWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            GabrielFuelWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Tagesziel")
        .description("Verbleibende Kalorien & Makros für heute.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#Preview(as: .systemSmall) {
    GabrielFuelWidget()
} timeline: {
    FuelEntry(date: .now, snapshot: nil)
}
