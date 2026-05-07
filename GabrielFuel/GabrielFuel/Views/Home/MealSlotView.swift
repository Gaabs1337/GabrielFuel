import SwiftUI

extension MealType {
    var accentColor: Color {
        switch self {
        case .breakfast: return Color(hex: "#FFB830")
        case .lunch:     return Color(hex: "#FF7A35")
        case .dinner:    return Color(hex: "#5B6FE8")
        case .snack:     return Color(hex: "#2CC59A")
        }
    }
}

struct MealSlotView: View {
    let mealType: MealType
    let entries: [LogEntry]
    let useKJ: Bool
    let onAdd: () -> Void
    let onDelete: (LogEntry) -> Void
    let onEdit: (LogEntry) -> Void

    private var totalCalories: Double { NutritionCalculator.totalCalories(from: entries) }

    var body: some View {
        HStack(spacing: 0) {
            // Colored left accent bar
            Rectangle()
                .fill(mealType.accentColor)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 0) {
                // Slot header
                HStack(spacing: 10) {
                    Image(systemName: mealType.icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(mealType.accentColor)
                        .frame(width: 32, height: 32)
                        .background(mealType.accentColor.opacity(0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(mealType.rawValue)
                            .font(.headline)
                        if !entries.isEmpty {
                            Text("\(entries.count) Eintr\(entries.count == 1 ? "ag" : "äge")")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Spacer()

                    if !entries.isEmpty {
                        Text(NutritionCalculator.formatCalories(totalCalories, useKJ: useKJ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary.opacity(0.75))
                            .contentTransition(.numericText())
                            .animation(.easeInOut(duration: 0.25), value: totalCalories)
                    }

                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(mealType.accentColor)
                            .frame(width: 30, height: 30)
                            .background(mealType.accentColor.opacity(0.13))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)

                if !entries.isEmpty {
                    Divider()
                        .padding(.leading, 14)

                    ForEach(entries) { entry in
                        Button {
                            onEdit(entry)
                        } label: {
                            LogEntryRow(entry: entry, useKJ: useKJ, accentColor: mealType.accentColor)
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
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct LogEntryRow: View {
    let entry: LogEntry
    let useKJ: Bool
    let accentColor: Color

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(accentColor.opacity(0.3))
                .frame(width: 5, height: 5)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.foodName)
                    .font(.subheadline)
                Text(entry.servings == 1.0
                    ? "1 Portion"
                    : String(format: "%.1f Portionen", entry.servings)
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Text(NutritionCalculator.formatCalories(entry.calories, useKJ: useKJ))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
