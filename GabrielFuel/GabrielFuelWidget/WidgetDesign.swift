//
//  WidgetDesign.swift
//  GabrielFuelWidget
//
//  Visual building blocks shared by all widgets and the Live Activity: the dark
//  glow backgrounds, glowing rings and macro bars of the app's premium Home.
//  Pure SwiftUI on purpose (no WidgetKit), so the look can be rendered and
//  checked outside a widget host.
//

import SwiftUI

// MARK: - Palette

enum WidgetPalette {
    static func hex(_ value: UInt32, _ opacity: Double = 1) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: opacity
        )
    }

    static let seaGlass = hex(0x3FD1AE)
    static let seaGlassDeep = hex(0x0E9C80)
    static let ember = hex(0xFF9F43)
    static let emberDeep = hex(0xF0612E)
    static let protein = hex(0xD0738A)
    static let carbs = hex(0xE6B65C)
    static let fat = hex(0xA77BB5)
    static let water = hex(0x5AB8FF)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.38)
    static let track = Color.white.opacity(0.09)
}

// MARK: - Background

/// Deep gradient with a soft coloured glow behind the hero element, the same
/// mood as the app's Home hero card.
struct PremiumWidgetBackground: View {
    enum Mood { case sea, ember }
    var mood: Mood = .sea
    /// Where the glow sits, in unit coordinates.
    var glowCenter: UnitPoint = UnitPoint(x: 0.3, y: 0.35)

    private var colors: (top: Color, bottom: Color, glow: Color) {
        switch mood {
        case .sea: return (WidgetPalette.hex(0x10241F), WidgetPalette.hex(0x050B0A), WidgetPalette.seaGlass)
        case .ember: return (WidgetPalette.hex(0x2A170C), WidgetPalette.hex(0x0B0705), WidgetPalette.ember)
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [colors.top, colors.bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [colors.glow.opacity(0.28), colors.glow.opacity(0)],
                center: glowCenter, startRadius: 4, endRadius: 150
            )
            // Hairline highlight along the top edge for a glassy finish.
            LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center)
        }
    }
}

// MARK: - Ring

/// Ring with a gradient arc, soft glow and a bright tip — the app's hero ring.
struct GlowRing: View {
    let progress: Double
    var lineWidth: CGFloat = 10
    var colors: [Color] = [WidgetPalette.seaGlassDeep, WidgetPalette.seaGlass]
    var glow: Color = WidgetPalette.seaGlass

    private var clamped: Double { min(max(progress, 0), 1) }

    var body: some View {
        ZStack {
            Circle().stroke(WidgetPalette.track, lineWidth: lineWidth)
            if clamped > 0 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(colors: colors, center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360 * clamped)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: glow.opacity(0.65), radius: lineWidth * 0.7)
                GeometryReader { geo in
                    let radius = min(geo.size.width, geo.size.height) / 2
                    let angle = Angle.degrees(360 * clamped - 90)
                    Circle()
                        .fill(Color.white)
                        .frame(width: lineWidth * 0.42, height: lineWidth * 0.42)
                        .shadow(color: glow, radius: 3)
                        .position(x: geo.size.width / 2 + cos(angle.radians) * radius,
                                  y: geo.size.height / 2 + sin(angle.radians) * radius)
                }
            }
        }
    }
}

// MARK: - Macro bar

struct MacroBarRow: View {
    let label: String
    let grams: Double
    let goal: Double?
    let color: Color
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: compact ? 10 : 11, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetPalette.textSecondary)
                Spacer(minLength: 2)
                Text(goal.map { "\(Int(grams.rounded()))/\(Int($0))g" } ?? "\(Int(grams.rounded()))g")
                    .font(.system(size: compact ? 10 : 11, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetPalette.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            GeometryReader { geo in
                let fraction = goal.map { $0 > 0 ? min(grams / $0, 1) : 0 } ?? 0
                ZStack(alignment: .leading) {
                    Capsule().fill(WidgetPalette.track)
                    Capsule()
                        .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(geo.size.width * fraction, fraction > 0 ? 4 : 0))
                        .shadow(color: color.opacity(0.6), radius: 3)
                }
            }
            .frame(height: compact ? 4 : 5)
        }
    }
}

// MARK: - Calorie widget content

struct CalorieWidgetData {
    var consumed: Double
    var goal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var proteinGoal: Double?
    var carbsGoal: Double?
    var fatGoal: Double?
    var waterMl: Int
    /// Unit of `consumed` and `goal`.
    var energyUnit = "kcal"

    var remaining: Int { Int((goal - consumed).rounded()) }
    var progress: Double { goal > 0 ? consumed / goal : 0 }
    var isOver: Bool { goal > 0 && consumed > goal * 1.0 }
    var ringColors: [Color] {
        isOver ? [WidgetPalette.ember, WidgetPalette.emberDeep] : [WidgetPalette.seaGlassDeep, WidgetPalette.seaGlass]
    }
    var glow: Color { isOver ? WidgetPalette.emberDeep : WidgetPalette.seaGlass }
}

struct CalorieRingCenter: View {
    let data: CalorieWidgetData
    var numberSize: CGFloat = 30

    var body: some View {
        VStack(spacing: 0) {
            Text(data.goal > 0 ? abs(data.remaining).formatted() : "–")
                .font(.system(size: numberSize, weight: .heavy, design: .rounded))
                .foregroundStyle(WidgetPalette.textPrimary)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(data.remaining >= 0 ? "\(data.energyUnit) übrig" : "\(data.energyUnit) drüber")
                .font(.system(size: numberSize * 0.34, weight: .semibold, design: .rounded))
                .foregroundStyle(data.isOver ? WidgetPalette.ember : WidgetPalette.textSecondary)
        }
    }
}

struct CalorieSmallContent: View {
    let data: CalorieWidgetData

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                GlowRing(progress: data.progress, lineWidth: 11, colors: data.ringColors, glow: data.glow)
                CalorieRingCenter(data: data, numberSize: 27)
                    .padding(14)
            }
            HStack(spacing: 6) {
                macroDot(data.protein, data.proteinGoal, WidgetPalette.protein)
                macroDot(data.carbs, data.carbsGoal, WidgetPalette.carbs)
                macroDot(data.fat, data.fatGoal, WidgetPalette.fat)
            }
            .frame(height: 4)
        }
    }

    /// Thin bar per macro, filled to its goal (or just a dot without one).
    private func macroDot(_ grams: Double, _ goal: Double?, _ color: Color) -> some View {
        GeometryReader { geo in
            let fraction = goal.map { $0 > 0 ? min(grams / $0, 1) : 0 } ?? (grams > 0 ? 1 : 0)
            ZStack(alignment: .leading) {
                Capsule().fill(WidgetPalette.track)
                Capsule().fill(color)
                    .frame(width: geo.size.width * fraction)
                    .shadow(color: color.opacity(0.6), radius: 2)
            }
        }
    }
}

struct CalorieMediumContent<Actions: View>: View {
    let data: CalorieWidgetData
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                GlowRing(progress: data.progress, lineWidth: 11, colors: data.ringColors, glow: data.glow)
                CalorieRingCenter(data: data, numberSize: 28)
                    .padding(14)
            }
            .frame(width: 118, height: 118)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text("HEUTE")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(1.4)
                        .foregroundStyle(WidgetPalette.seaGlass)
                    Spacer()
                    if data.goal > 0 {
                        Text("\(Int(data.consumed.rounded()).formatted()) / \(Int(data.goal).formatted())")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(WidgetPalette.textSecondary)
                            .monospacedDigit()
                    }
                }
                MacroBarRow(label: "Protein", grams: data.protein, goal: data.proteinGoal, color: WidgetPalette.protein, compact: true)
                MacroBarRow(label: "Carbs", grams: data.carbs, goal: data.carbsGoal, color: WidgetPalette.carbs, compact: true)
                MacroBarRow(label: "Fett", grams: data.fat, goal: data.fatGoal, color: WidgetPalette.fat, compact: true)
                actions()
                    .padding(.top, 1)
            }
        }
    }
}

/// Glassy capsule used for the widget's action buttons.
struct GlassChip: View {
    let icon: String
    let title: String
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .heavy))
            Text(title).font(.system(size: 11, weight: .bold, design: .rounded))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule().fill(tint.opacity(0.16)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.6))
    }
}

// MARK: - Fasting content

/// Typical fasting phases (KEEP IN SYNC with FastingPhase in the app).
enum WidgetFastingPhase {
    static let all: [(hour: Double, emoji: String, title: String)] = [
        (0, "🍽️", "Verdauung"), (4, "🩸", "Blutzucker sinkt"), (12, "🔥", "Fettverbrennung"),
        (16, "⚡️", "Ketose beginnt"), (24, "✨", "Autophagie"),
    ]

    static func current(hours: Double) -> (hour: Double, emoji: String, title: String) {
        all.last { hours >= $0.hour } ?? all[0]
    }
}

struct FastingWidgetData {
    var start: Date
    var goalEnd: Date
    var planLabel: String
    var now: Date

    var goalHours: Double { goalEnd.timeIntervalSince(start) / 3600 }
    var hours: Double { max(0, now.timeIntervalSince(start)) / 3600 }
    var progress: Double { goalHours > 0 ? hours / goalHours : 0 }
    var reached: Bool { now >= goalEnd }
    var ringColors: [Color] {
        reached ? [WidgetPalette.seaGlassDeep, WidgetPalette.seaGlass] : [WidgetPalette.emberDeep, WidgetPalette.ember]
    }
    var glow: Color { reached ? WidgetPalette.seaGlass : WidgetPalette.ember }
    var accent: Color { reached ? WidgetPalette.seaGlass : WidgetPalette.ember }
    var phase: (hour: Double, emoji: String, title: String) { WidgetFastingPhase.current(hours: hours) }
    var goalTime: String { goalEnd.formatted(date: .omitted, time: .shortened) }
}

/// Live "h:mm:ss" since the start, ticking without timeline reloads.
struct FastingTimerText: View {
    let start: Date
    var size: CGFloat

    var body: some View {
        Text(start, style: .timer)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(WidgetPalette.textPrimary)
            .monospacedDigit()
            .minimumScaleFactor(0.55)
            .lineLimit(1)
    }
}

struct FastingSmallContent: View {
    let data: FastingWidgetData

    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Text(data.planLabel)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(data.accent)
                Spacer()
                Text(data.reached ? "Ziel ✓" : "Ziel \(data.goalTime)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
            ZStack {
                GlowRing(progress: data.progress, lineWidth: 9, colors: data.ringColors, glow: data.glow)
                VStack(spacing: 1) {
                    Text(data.phase.emoji).font(.system(size: 18))
                    FastingTimerText(start: data.start, size: 17)
                        .multilineTextAlignment(.center)
                }
                .padding(12)
            }
        }
    }
}

struct FastingMediumContent: View {
    let data: FastingWidgetData

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                GlowRing(progress: data.progress, lineWidth: 11, colors: data.ringColors, glow: data.glow)
                Text(data.phase.emoji).font(.system(size: 30))
            }
            .frame(width: 112, height: 112)

            VStack(alignment: .leading, spacing: 5) {
                Text(data.reached ? "ZIEL ERREICHT" : "INTERVALLFASTEN · \(data.planLabel)")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(data.accent)
                    .lineLimit(1)
                FastingTimerText(start: data.start, size: 30)
                Text(data.phase.title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetPalette.textPrimary)
                HStack(spacing: 4) {
                    ForEach(WidgetFastingPhase.all.indices, id: \.self) { index in
                        let item = WidgetFastingPhase.all[index]
                        Capsule()
                            .fill(data.hours >= item.hour ? data.accent : WidgetPalette.track)
                            .frame(height: 4)
                            .shadow(color: data.hours >= item.hour ? data.accent.opacity(0.6) : .clear, radius: 2)
                    }
                }
                .padding(.top, 2)
                Text("Ziel \(data.goalTime)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }
}

struct FastingIdleContent: View {
    var wide = false

    var body: some View {
        if wide {
            HStack(spacing: 16) {
                ring(size: 100, emoji: 30)
                idleText
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ring(size: 62, emoji: 22)
                Spacer(minLength: 6)
                idleText
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func ring(size: CGFloat, emoji: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(WidgetPalette.ember.opacity(0.35), style: StrokeStyle(lineWidth: 3, dash: [2, 5]))
            Text("⏱").font(.system(size: emoji))
        }
        .frame(width: size, height: size)
        .shadow(color: WidgetPalette.ember.opacity(0.35), radius: 8)
    }

    private var idleText: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Intervallfasten")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(WidgetPalette.textPrimary)
            Text("Tippen zum Starten")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(WidgetPalette.ember)
        }
    }
}

// MARK: - Live Activity lock screen

struct FastingActivityContent: View {
    let data: FastingWidgetData

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text(data.phase.emoji)
                    .font(.system(size: 24))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(data.accent.opacity(0.18)))
                    .overlay(Circle().strokeBorder(data.accent.opacity(0.5), lineWidth: 1))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Gefastet · \(data.planLabel)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(WidgetPalette.textSecondary)
                    FastingTimerText(start: data.start, size: 30)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(data.phase.title)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(data.accent)
                    Text("Ziel \(data.goalTime)")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(WidgetPalette.textPrimary)
                }
            }
            ProgressView(timerInterval: data.start...max(data.goalEnd, data.start.addingTimeInterval(60)), countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(data.accent)
        }
        .padding(16)
    }
}
