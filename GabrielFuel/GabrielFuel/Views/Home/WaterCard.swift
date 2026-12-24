import SwiftUI
import SwiftData

/// Home card showing today's water intake vs daily goal. Tap "+" to add.
struct WaterCard: View {
    @Query private var entries: [WaterEntry]
    @Query private var settings: [UserSettings]
    let date: Date
    @State private var showAdd = false

    init(date: Date) {
        self.date = date
        let dayStart = Calendar.current.startOfDay(for: date)
        let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        _entries = Query(filter: #Predicate<WaterEntry> { $0.date >= dayStart && $0.date < nextDay })
    }

    private var todayMl: Int { entries.reduce(0) { $0 + $1.amountMl } }
    private var goalMl: Int { settings.first?.dailyWaterGoalMl ?? 2000 }
    private var progress: Double {
        guard goalMl > 0 else { return 0 }
        return min(1.0, Double(todayMl) / Double(goalMl))
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "drop.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.water)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.water.opacity(0.12)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Wasser").font(.appHeadline)
                    Spacer()
                    Text("\(todayMl) / \(goalMl) ml")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                }
                ProgressView(value: progress)
                    .tint(Color.water)
            }

            Button {
                showAdd = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.water)
                    .frame(width: 32, height: 32)
                    .background(Color.water.opacity(0.12))
                    .clipShape(Circle())
                    .minimumTapArea(visualSize: 32)
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.92))
            .accessibilityLabel("Wasser hinzufügen")
        }
        .padding(14)
        .premiumCard()
        .sheet(isPresented: $showAdd) {
            AddWaterSheet(date: date)
        }
    }
}
