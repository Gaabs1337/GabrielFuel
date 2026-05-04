import SwiftUI

struct DaySummaryHeader: View {
    let entries: [LogEntry]
    let goal: Double
    let useKJ: Bool

    @State private var pulse = false

    private let ringDiameter: CGFloat = 200
    private let strokeWidth: CGFloat = 18

    private var consumed: Double { NutritionCalculator.totalCalories(from: entries) }
    private var remaining: Double { goal - consumed }
    private var progress: Double { goal > 0 ? min(consumed / goal, 1.0) : 0 }
    private var isOverGoal: Bool { consumed > goal }

    private var ringGradient: LinearGradient {
        isOverGoal
            ? LinearGradient(
                colors: [Color(hex: "#FF4444"), Color(hex: "#FF8C00")],
                startPoint: .topLeading, endPoint: .bottomTrailing
              )
            : LinearGradient(
                colors: [Color(hex: "#FF9A00"), Color(hex: "#FFCE00")],
                startPoint: .topLeading, endPoint: .bottomTrailing
              )
    }

    private var glowColor: Color {
        isOverGoal ? Color(hex: "#FF4444") : Color(hex: "#FF9A00")
    }

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                // Subtle outer glow ring
                Circle()
                    .stroke(glowColor.opacity(0.08), lineWidth: 28)
                    .frame(width: ringDiameter, height: ringDiameter)

                // Background track (pulses when empty)
                Circle()
                    .stroke(Color.primary.opacity(progress == 0 ? (pulse ? 0.12 : 0.05) : 0.07), lineWidth: strokeWidth)
                    .frame(width: ringDiameter, height: ringDiameter)
                    .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: pulse)

                // Progress arc
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        ringGradient,
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .shadow(color: glowColor.opacity(0.45), radius: 10, x: 0, y: 0)
                    .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)

                // Glowing tip dot
                if progress > 0.02 && progress < 0.99 {
                    tipDot
                        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
                }

                // Center content
                VStack(spacing: 4) {
                    Text(NutritionCalculator.formatCalories(consumed, useKJ: useKJ))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: consumed)

                    Text("von \(NutritionCalculator.formatCalories(goal, useKJ: useKJ))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // Status pill
            HStack(spacing: 6) {
                Image(systemName: isOverGoal ? "exclamationmark.triangle.fill" : "bolt.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isOverGoal ? .red : glowColor)

                Text(isOverGoal
                    ? "\(NutritionCalculator.formatCalories(abs(remaining), useKJ: useKJ)) über Ziel"
                    : "\(NutritionCalculator.formatCalories(remaining, useKJ: useKJ)) verbleibend"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isOverGoal ? .red : .primary)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.25), value: remaining)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                Capsule()
                    .fill(isOverGoal
                        ? Color.red.opacity(0.12)
                        : glowColor.opacity(0.12)
                    )
            )
        }
        .padding(.vertical, 28)
        .onAppear { pulse = true }
    }

    // Glowing dot at the leading tip of the progress arc
    private var tipDot: some View {
        let arcRadius = (ringDiameter - strokeWidth) / 2
        let angleDeg = -90.0 + 360.0 * progress
        let angleRad = CGFloat(angleDeg) * .pi / 180.0
        return Circle()
            .fill(glowColor)
            .frame(width: strokeWidth, height: strokeWidth)
            .shadow(color: glowColor, radius: 7, x: 0, y: 0)
            .shadow(color: glowColor.opacity(0.5), radius: 14, x: 0, y: 0)
            .offset(x: arcRadius * cos(angleRad), y: arcRadius * sin(angleRad))
    }
}
