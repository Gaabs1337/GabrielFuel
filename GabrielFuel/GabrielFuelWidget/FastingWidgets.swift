//
//  FastingWidgets.swift
//  GabrielFuelWidget
//
//  Fasting timer on the Lock Screen / Home Screen and as a Live Activity
//  (Lock Screen banner + Dynamic Island). Timers use SwiftUI's timer text and
//  timer-interval progress views, so they tick without app updates.
//

import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Shared data contract (KEEP IN SYNC with Models/Fasting.swift in the app)

struct FastingWidgetSnapshot: Codable {
    var start: Date?
    var goalEnd: Date?
    var planLabel: String
}

struct FastingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var goalEnd: Date
    }
    var planLabel: String
}

private let fastingOrange = Color(red: 1.0, green: 0.62, blue: 0.2)
private let fastingDone = Color(red: 0.36, green: 0.85, blue: 0.72)

private enum FastingWidgetStore {
    static func current() -> FastingWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: "group.com.gabrielfuel.app"),
              let data = defaults.data(forKey: "fastingWidgetSnapshot") else { return nil }
        return try? JSONDecoder().decode(FastingWidgetSnapshot.self, from: data)
    }
}

// MARK: - Static widget

struct FastingEntry: TimelineEntry {
    let date: Date
    let snapshot: FastingWidgetSnapshot?
}

struct FastingProvider: TimelineProvider {
    func placeholder(in context: Context) -> FastingEntry {
        FastingEntry(date: .now, snapshot: FastingWidgetSnapshot(
            start: .now.addingTimeInterval(-11 * 3600), goalEnd: .now.addingTimeInterval(5 * 3600), planLabel: "16:8"
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (FastingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : FastingEntry(date: .now, snapshot: FastingWidgetStore.current()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FastingEntry>) -> Void) {
        let snapshot = FastingWidgetStore.current()
        var entries = [FastingEntry(date: .now, snapshot: snapshot)]
        // One extra entry at the goal so the "reached" state flips on time.
        if let goalEnd = snapshot?.goalEnd, goalEnd > .now {
            entries.append(FastingEntry(date: goalEnd, snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct FastingWidgetView: View {
    let entry: FastingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let start = entry.snapshot?.start, let goalEnd = entry.snapshot?.goalEnd {
            active(start: start, goalEnd: goalEnd)
        } else {
            idle
        }
    }

    private func active(start: Date, goalEnd: Date) -> some View {
        let reached = entry.date >= goalEnd
        let tint = reached ? fastingDone : fastingOrange
        return Group {
            switch family {
            case .accessoryCircular:
                ProgressView(timerInterval: start...goalEnd, countsDown: false) {
                    Text("⏱")
                } currentValueLabel: {
                    Text(start, style: .timer).font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .progressViewStyle(.circular)
                .tint(tint)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(reached ? "Fastenziel erreicht" : "Fasten · \(entry.snapshot?.planLabel ?? "")")
                        .font(.system(size: 12, weight: .bold))
                    Text(start, style: .timer)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                    ProgressView(timerInterval: start...goalEnd, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .tint(tint)
                }
            case .accessoryInline:
                Text("⏱ \(start, style: .timer)")
            default:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("⏱").font(.system(size: 16))
                        Text(entry.snapshot?.planLabel ?? "")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(reached ? "Ziel erreicht 🎉" : "Gefastet")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(start, style: .timer)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                    ProgressView(timerInterval: start...goalEnd, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .tint(tint)
                    Text("Ziel \(goalEnd.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(URL(string: "gabrielfuel://fasting"))
    }

    @ViewBuilder
    private var idle: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Text("⏱").font(.system(size: 20))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Intervallfasten").font(.system(size: 13, weight: .bold))
                Text("Tippen zum Starten").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        case .accessoryInline:
            Text("⏱ Fasten starten")
        default:
            VStack(alignment: .leading, spacing: 6) {
                Text("⏱").font(.system(size: 24))
                Spacer(minLength: 0)
                Text("Intervallfasten").font(.system(size: 15, weight: .heavy, design: .rounded))
                Text("Tippen zum Starten").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
        }
    }
}

struct GabrielFuelFastingWidget: Widget {
    let kind = "GabrielFuelFastingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FastingProvider()) { entry in
            FastingWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Intervallfasten")
        .description("Dein laufendes Fasten mit Timer und Ziel.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Live Activity

struct FastingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FastingActivityAttributes.self) { context in
            lockScreen(context)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let start = context.state.start
            let goalEnd = context.state.goalEnd
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ProgressView(timerInterval: start...goalEnd, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        Text("⏱")
                    }
                    .progressViewStyle(.circular)
                    .tint(fastingOrange)
                    .frame(width: 44, height: 44)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text("Gefastet").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                        Text(start, style: .timer)
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(context.attributes.planLabel).font(.system(size: 13, weight: .heavy, design: .rounded))
                        Text("Ziel \(goalEnd.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: start...goalEnd, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .tint(fastingOrange)
                }
            } compactLeading: {
                Text("⏱")
            } compactTrailing: {
                Text(start, style: .timer)
                    .monospacedDigit()
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .frame(maxWidth: 52)
                    .foregroundStyle(fastingOrange)
            } minimal: {
                ProgressView(timerInterval: start...goalEnd, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    Text("⏱").font(.system(size: 10))
                }
                .progressViewStyle(.circular)
                .tint(fastingOrange)
            }
            .widgetURL(URL(string: "gabrielfuel://fasting"))
        }
    }

    private func lockScreen(_ context: ActivityViewContext<FastingActivityAttributes>) -> some View {
        let start = context.state.start
        let goalEnd = context.state.goalEnd
        return HStack(spacing: 14) {
            ProgressView(timerInterval: start...goalEnd, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                Text("⏱").font(.system(size: 18))
            }
            .progressViewStyle(.circular)
            .tint(fastingOrange)
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text("Intervallfasten · \(context.attributes.planLabel)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text(start, style: .timer)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Ziel").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                Text(goalEnd.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(fastingOrange)
            }
        }
        .padding(16)
    }
}
