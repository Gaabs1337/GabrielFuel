import SwiftUI
import SwiftData

/// Compact icon rail for the three add modes. Switches to a horizontal scroll
/// for accessibility Dynamic Type instead of crushing labels.
struct AddFoodModeBar: View {
    @Binding var selection: AddFoodTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func button(for tab: AddFoodTab, flexible: Bool) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(tab.rawValue)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(selection == tab ? Color.seaGlass : Color.textSecondary)
            .frame(maxWidth: flexible ? .infinity : nil, minHeight: 48)
            .frame(minWidth: flexible ? nil : 72)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.compact, style: .continuous)
                    .fill(selection == tab ? Color.seaGlass.opacity(0.13) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressStyle())
        .accessibilityLabel(tab.accessibilityLabel)
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
        .accessibilityIdentifier("addfood.mode.\(tab.rawValue)")
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(AddFoodTab.allCases, id: \.self) { button(for: $0, flexible: false) }
                }
            }
        } else {
            HStack(spacing: 4) {
                ForEach(AddFoodTab.allCases, id: \.self) { button(for: $0, flexible: true) }
            }
        }
    }
}

/// Emoji meal chips with a sliding glow pill; replaces the stock segmented picker.
struct MealChipPicker: View {
    @Binding var selection: MealType
    @Namespace private var pillNS

    static func emoji(_ meal: MealType) -> String {
        switch meal {
        case .breakfast: return "🥐"
        case .lunch: return "☀️"
        case .dinner: return "🌙"
        case .snack: return "🍪"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(MealType.allCases, id: \.self) { meal in
                let selected = selection == meal
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { selection = meal }
                } label: {
                    HStack(spacing: 4) {
                        Text(Self.emoji(meal))
                            .font(.system(size: 14))
                        Text(AddFoodSheet.shortLabel(meal))
                            .font(.system(size: 13, weight: selected ? .bold : .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(selected ? Color.textPrimary : Color.textSecondary)
                    .padding(.horizontal, selected ? 5 : 0)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background {
                        if selected {
                            Capsule()
                                .fill(Color.bgTertiary)
                                .overlay(Capsule().strokeBorder(Color.seaGlass.opacity(0.55), lineWidth: 1))
                                .shadow(color: Color.seaGlass.opacity(0.28), radius: 8)
                                .matchedGeometryEffect(id: "mealPill", in: pillNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(PremiumPressStyle())
                .accessibilityLabel(AddFoodSheet.shortLabel(meal))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.bgSecondary))
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
    }
}

/// Floating confirmation card after a log, with undo.
struct UndoAddToast: View {
    let message: String
    let onUndo: () -> Void
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Color.onAccent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.seaGlass))
                .shadow(color: Color.seaGlass.opacity(0.6), radius: 6)
                .scaleEffect(appeared ? 1 : 0.4)
            Text(message)
                .font(.appBody.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Rückgängig", action: onUndo)
                .font(.appBody.weight(.bold))
                .foregroundStyle(Color.seaGlass)
                .frame(minHeight: 44)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.bgTertiary)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.seaGlass.opacity(0.3), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .offset(y: appeared ? 0 : 30)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { appeared = true }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Toolbar capsule in the add sheet: how much of today is left, live while logging.
struct SheetBudgetPill: View {
    let date: Date
    @Query private var settings: [UserSettings]
    @Query private var entries: [LogEntry]

    init(date: Date) {
        self.date = date
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= start && $0.date < end })
    }

    var body: some View {
        let goal = settings.first?.dailyCalorieGoal ?? 0
        let eaten = entries.reduce(0) { $0 + $1.calories }
        if goal > 0 {
            let remaining = Energy.remaining(goal: goal, eaten: eaten)
            let fraction = min(eaten / goal, 1)
            HStack(spacing: 6) {
                ZStack {
                    Circle().stroke(Color.seaGlass.opacity(0.18), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(remaining < 0 ? Color.warningRed : Color.seaGlass,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 16, height: 16)
                Text(remaining >= 0 ? "\(remaining.formatted())" : "+\((-remaining).formatted())")
                    .font(.appNumericSm)
                    .foregroundStyle(remaining < 0 ? Color.warningRed : Color.textPrimary)
                    .contentTransition(.numericText(value: Double(remaining)))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.bgTertiary))
            .fixedSize()
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: remaining)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(remaining >= 0 ? "Heute noch \(remaining) \(Energy.spokenUnit) übrig" : "Heute \(-remaining) \(Energy.spokenUnit) über dem Ziel")
            .accessibilityIdentifier("addfood.budget")
        }
    }
}

/// Brief confirmation banner after a scanned product was logged — keeps the
/// multi-scan loop tight: scan → portion → toast → next scan.
struct ScanSuccessToast: View {
    let name: String
    let kcal: Double

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.seaGlass)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(Energy.text(kcal)) hinzugefügt")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlassSurface(in: Capsule(style: .continuous), tint: Color.seaGlass)
    }
}
