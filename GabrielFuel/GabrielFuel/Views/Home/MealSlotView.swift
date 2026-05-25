import SwiftUI

struct MealSlotView: View {
    let mealType: MealType
    let entries: [LogEntry]
    let useKJ: Bool
    let onAdd: () -> Void
    let onDelete: (LogEntry) -> Void
    let onEdit: (LogEntry) -> Void

    private var totalCalories: Double {
        NutritionCalculator.totalCalories(from: entries)
    }

    var body: some View {
        let pair = mealType.pair
        VStack(alignment: .leading, spacing: 0) {
            // Header row
            HStack(spacing: 10) {
                MealPill(meal: mealType, compact: true)

                if !entries.isEmpty {
                    Text("\(entries.count) Eintr\(entries.count == 1 ? "ag" : "äge")")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }

                Spacer()

                if !entries.isEmpty {
                    Text(NutritionCalculator.formatCalories(totalCalories, useKJ: useKJ))
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary.opacity(0.75))
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: totalCalories)
                }

                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.seaGlass)
                        .frame(width: 30, height: 30)
                        .background(Color.seaGlass.opacity(0.13))
                        .clipShape(Circle())
                }
                .accessibilityLabel("\(mealType.rawValue) hinzufügen")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)

            if !entries.isEmpty {
                Rectangle()
                    .fill(Color.themeBorder)
                    .frame(height: 0.5)
                    .padding(.leading, 14)

                ForEach(entries) { entry in
                    Button {
                        onEdit(entry)
                    } label: {
                        LogEntryRow(entry: entry, useKJ: useKJ, mealContext: mealType)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            onDelete(entry)
                        } label: {
                            Label("Löschen", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [pair.bg.opacity(0.12), pair.bg.opacity(0.05)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }
}

struct LogEntryRow: View {
    let entry: LogEntry
    let useKJ: Bool
    let mealContext: MealType

    var body: some View {
        HStack(spacing: 12) {
            FoodThumbnail(foodName: entry.foodName, mealContext: mealContext, size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.foodName)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Text(portionDescription(entry))
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
            }

            Spacer()

            Text(NutritionCalculator.formatCalories(entry.calories, useKJ: useKJ))
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// "2 Stück" / "73 g" / "1,5 Portion" — no pluralization (colloquial German).
    private func portionDescription(_ entry: LogEntry) -> String {
        let qty = entry.servings
        let qtyStr = qty == floor(qty) ? String(Int(qty)) : String(format: "%g", qty)
        return "\(qtyStr) \(entry.servingLabel ?? "Portion")"
    }
}
