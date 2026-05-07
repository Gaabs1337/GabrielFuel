import SwiftUI
import SwiftData

/// Home card showing today's water intake vs daily goal. Tap "+" to add.
struct WaterCard: View {
    @Query private var entries: [WaterEntry]
    @Query private var settings: [UserSettings]
    let date: Date
    @State private var showAdd = false

    private var dayEntries: [WaterEntry] {
        let day = Calendar.current.startOfDay(for: date)
        return entries.filter { Calendar.current.startOfDay(for: $0.date) == day }
    }

    private var todayMl: Int { dayEntries.reduce(0) { $0 + $1.amountMl } }
    private var goalMl: Int { settings.first?.dailyWaterGoalMl ?? 2000 }
    private var progress: Double {
        guard goalMl > 0 else { return 0 }
        return min(1.0, Double(todayMl) / Double(goalMl))
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "drop.fill")
                .font(.title2)
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Wasser").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(todayMl) / \(goalMl) ml")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showAdd) {
            AddWaterSheet(date: date)
        }
    }
}
