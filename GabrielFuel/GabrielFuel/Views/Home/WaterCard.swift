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
                .font(.appTitle)
                .foregroundStyle(.blue)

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
                    .tint(.blue)
            }

            Button {
                showAdd = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.blue)
                    .frame(width: 30, height: 30)
                    .background(Color.blue.opacity(0.13))
                    .clipShape(Circle())
                    .minimumTapArea(visualSize: 30)
            }
            .accessibilityLabel("Wasser hinzufügen")
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
        .sheet(isPresented: $showAdd) {
            AddWaterSheet(date: date)
        }
    }
}
