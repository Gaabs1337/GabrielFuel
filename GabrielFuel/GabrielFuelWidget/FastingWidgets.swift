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

// MARK: - Shared data contract
// `FastingWidgetSnapshot` and `FastingActivityAttributes` live in `SharedContracts.swift`.

private let fastingOrange = WidgetPalette.ember
private let fastingDone = WidgetPalette.seaGlass

private enum FastingWidgetStore {
    static func current() -> FastingWidgetSnapshot? {
        guard let defaults = AppGroupConfig.sharedDefaults,
              let data = defaults.data(forKey: AppGroupConfig.fastingWidgetKey) else { return nil }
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
        let now = Date()
        var entries = [FastingEntry(date: now, snapshot: snapshot)]
        // The glowing ring is drawn from the entry date, so precompute an entry
        // every 10 minutes until 2 h past the goal, plus the goal & phase boundaries up to 24 h.
        if let start = snapshot?.start, let goalEnd = snapshot?.goalEnd {
            let safeGoalEnd = max(goalEnd, start.addingTimeInterval(60))
            var date = now.addingTimeInterval(600)
            while date < safeGoalEnd.addingTimeInterval(2 * 3600) && entries.count < 144 {
                entries.append(FastingEntry(date: date, snapshot: snapshot))
                date = date.addingTimeInterval(600)
            }
            if safeGoalEnd > now { entries.append(FastingEntry(date: safeGoalEnd, snapshot: snapshot)) }
            for phaseHour in [4.0, 12.0, 16.0, 24.0] {
                let boundary = start.addingTimeInterval(phaseHour * 3600)
                if boundary > now {
                    entries.append(FastingEntry(date: boundary, snapshot: snapshot))
                }
            }
            entries.sort { $0.date < $1.date }
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

private func safeTimerInterval(start: Date, goalEnd: Date) -> ClosedRange<Date> {
    start...max(goalEnd, start.addingTimeInterval(60))
}

struct FastingWidgetView: View {
    let entry: FastingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let start = entry.snapshot?.start, let goalEnd = entry.snapshot?.goalEnd {
                active(start: start, goalEnd: goalEnd)
            } else {
                idle
            }
        }
        .widgetURL(URL(string: "gabrielfuel://fasting"))
    }

    private func data(start: Date, goalEnd: Date) -> FastingWidgetData {
        FastingWidgetData(start: start, goalEnd: goalEnd, planLabel: entry.snapshot?.planLabel ?? "", now: entry.date)
    }

    private func active(start: Date, goalEnd: Date) -> some View {
        let safeEnd = max(goalEnd, start.addingTimeInterval(60))
        let interval = safeTimerInterval(start: start, goalEnd: goalEnd)
        let reached = entry.date >= safeEnd
        let tint = reached ? fastingDone : fastingOrange
        return Group {
            switch family {
            case .accessoryCircular:
                ProgressView(timerInterval: interval, countsDown: false) {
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
                    ProgressView(timerInterval: interval, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .tint(tint)
                }
            case .accessoryInline:
                Text("⏱ \(start, style: .timer)")
            case .systemMedium:
                FastingMediumContent(data: data(start: start, goalEnd: safeEnd))
            default:
                FastingSmallContent(data: data(start: start, goalEnd: safeEnd))
            }
        }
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
        case .systemMedium:
            FastingIdleContent(wide: true)
        default:
            FastingIdleContent()
        }
    }
}

struct GabrielFuelFastingWidget: Widget {
    let kind = "GabrielFuelFastingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FastingProvider()) { entry in
            FastingWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    let reached = entry.snapshot?.goalEnd.map { entry.date >= $0 } ?? false
                    PremiumWidgetBackground(mood: reached ? .sea : .ember, glowCenter: UnitPoint(x: 0.3, y: 0.5))
                }
        }
        .configurationDisplayName("Intervallfasten")
        .description("Dein laufendes Fasten mit Timer und Ziel.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Live Activity

struct FastingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FastingActivityAttributes.self) { context in
            lockScreen(context)
                .activityBackgroundTint(WidgetPalette.hex(0x0B0705))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let start = context.state.start
            let goalEnd = max(context.state.goalEnd, start.addingTimeInterval(60))
            let interval = safeTimerInterval(start: start, goalEnd: goalEnd)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ProgressView(timerInterval: interval, countsDown: false) {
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
                    ProgressView(timerInterval: interval, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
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
                ProgressView(timerInterval: interval, countsDown: false) {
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
        FastingActivityContent(data: FastingWidgetData(
            start: context.state.start,
            goalEnd: context.state.goalEnd,
            planLabel: context.attributes.planLabel,
            now: Date()
        ))
        .background(PremiumWidgetBackground(mood: .ember, glowCenter: UnitPoint(x: 0.1, y: 0.3)))
    }
}
