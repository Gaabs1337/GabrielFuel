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

/// KEEP IN SYNC with FuelWidgetSnapshot in the app (HomeView.swift). Separate
/// target → can't share the type without extra build-membership wiring.
struct FuelWidgetSnapshot: Codable {
    var dayStart: Double   // startOfDay(today) as timeIntervalSince1970
    var consumed: Double
    var goal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    // Optional so snapshots written by pre-water builds still decode.
    var waterMl: Int? = nil
    var waterGoalMl: Int? = nil
}

enum FuelStore {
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
        FuelWidgetSnapshot(dayStart: 0, consumed: 1561, goal: 2200, protein: 138, carbs: 132, fat: 52)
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

private let tealLight = Color(hex: 0x45D4B2)   // app-icon gradient top
private let tealDeep  = Color(hex: 0x0A8C74)   // app-icon gradient bottom
private let macroProtein = Color(hex: 0xB85F75)
private let macroCarbs   = Color(hex: 0xDBAA52)
private let macroFat     = Color(hex: 0x9367A0)

// MARK: - Views

struct GabrielFuelWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    private var consumed: Double { entry.snapshot?.consumed ?? 0 }
    private var goal: Double { max(entry.snapshot?.goal ?? 0, 0) }
    private var remaining: Int { Int((goal - consumed).rounded()) }
    private var progress: Double { goal > 0 ? min(max(consumed / goal, 0), 1) : 0 }
    private var over: Bool { goal > 0 && consumed > goal }

    private var isAccessory: Bool {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: return true
        default: return false
        }
    }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if isAccessory {
                    Color.clear
                } else {
                    Rectangle().fill(.fill.tertiary)
                }
            }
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

    // MARK: Home-screen ring

    private func ring(lineWidth: CGFloat) -> some View {
        ZStack {
            Circle().stroke(tealDeep.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    over
                        ? AngularGradient(colors: [.orange, .red], center: .center)
                        : AngularGradient(colors: [tealLight, tealDeep, tealLight], center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: -1) {
                Text("\(abs(remaining))")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)
                Text(remaining >= 0 ? "übrig" : "drüber")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(lineWidth + 4)
        }
        .widgetAccentable()
    }

    private var smallView: some View {
        VStack(spacing: 7) {
            ring(lineWidth: 11)
            Text(goal > 0 ? "\(Int(consumed.rounded())) / \(Int(goal)) kcal" : "Kein Ziel gesetzt")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var waterMl: Int { entry.snapshot?.waterMl ?? 0 }

    private var mediumView: some View {
        HStack(spacing: 18) {
            ring(lineWidth: 10).frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text("HEUTE")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(tealDeep)
                if goal > 0 {
                    (Text("\(Int(consumed.rounded()))").foregroundStyle(.primary)
                        + Text(" / \(Int(goal)) kcal").foregroundStyle(.secondary))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                } else {
                    Text("Kein Ziel gesetzt")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Divider().padding(.vertical, 1)
                HStack(spacing: 16) {
                    macro("P", entry.snapshot?.protein ?? 0, macroProtein)
                    macro("KH", entry.snapshot?.carbs ?? 0, macroCarbs)
                    macro("F", entry.snapshot?.fat ?? 0, macroFat)
                }
                actionRow
            }
            Spacer(minLength: 0)
        }
    }

    /// Interactive row: one-tap water logging (AppIntent, runs without opening
    /// the app) + a deep link straight into the add-food sheet.
    private var actionRow: some View {
        HStack(spacing: 8) {
            Button(intent: LogWaterIntent()) {
                HStack(spacing: 4) {
                    Image(systemName: "drop.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("+250 ml")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(.blue.opacity(0.16)))
                .foregroundStyle(.blue)
            }
            .buttonStyle(.plain)

            Link(destination: URL(string: "gabrielfuel://add")!) {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                    Text("Loggen")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(tealDeep.opacity(0.16)))
                .foregroundStyle(tealDeep)
            }

            if waterMl > 0 {
                Text("\(waterMl) ml")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 1)
    }

    private func macro(_ label: String, _ grams: Double, _ color: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Text("\(Int(grams.rounded()))g")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
        }
    }

    // MARK: Lock-Screen (monochrome, tinted by the system)

    private var circularView: some View {
        Gauge(value: progress) {
            Text("kcal")
        } currentValueLabel: {
            Text("\(abs(remaining))")
                .minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("GabrielFuel")
                .font(.system(size: 13, weight: .bold))
            Text(goal > 0 ? "\(abs(remaining)) kcal \(remaining >= 0 ? "übrig" : "drüber")" : "Kein Ziel")
                .font(.system(size: 15, weight: .semibold))
            Gauge(value: progress) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
        }
    }

    private var inlineView: some View {
        Label("\(abs(remaining)) kcal \(remaining >= 0 ? "übrig" : "drüber")",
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
