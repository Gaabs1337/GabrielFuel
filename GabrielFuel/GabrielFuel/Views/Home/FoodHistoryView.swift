import SwiftUI
import SwiftData

struct FoodHistoryView: View {
    let mealType: MealType
    let date: Date
    let logEntries: [LogEntry]
    let allFoodItems: [FoodItem]
    let previousMeal: MealLogSnapshot?
    let suggestedCombo: SuggestedCombo?
    let suggestions: [MealFoodSuggestion]
    /// Foods logged moments ago; their rows briefly show a checkmark.
    let justLoggedKeys: Set<String>
    let onSelectFoodItem: (FoodItem) -> Void
    let onRepeatLog: (LogEntry) -> Void
    let onQuickLog: (FoodItem) -> Void
    let onRepeatMeal: (MealLogSnapshot) -> Void
    let onLogCombo: (SuggestedCombo) -> Void
    let onEditItem: (FoodItem) -> Void
    let onDeleteItem: (FoodItem) -> Void
    @State private var scope: FoodHistoryScope = .meal

    /// An undo can delete entries after the parent built this array; touching a
    /// deleted (and saved) model traps in SwiftData, so check at read time.
    private var liveEntries: [LogEntry] {
        logEntries.filter { !$0.isDeleted && $0.modelContext != nil }
    }

    private var recentEntries: [LogEntry] {
        FoodDatabaseViewModel.recentLoggedEntries(
            liveEntries,
            mealType: scope == .meal ? mealType : nil,
            limit: 50
        )
    }

    private var favorites: [FoodItem] {
        let mealEntries = liveEntries.filter { $0.mealType == mealType }
        let latestById = mealEntries.reduce(into: [UUID: Date]()) { latest, entry in
            guard let id = entry.foodItem?.id else { return }
            latest[id] = max(latest[id] ?? .distantPast, entry.date)
        }
        return allFoodItems.filter(\.isFavorite).sorted { lhs, rhs in
            let l = latestById[lhs.id], r = latestById[rhs.id]
            if l != r { return (l ?? .distantPast) > (r ?? .distantPast) }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func isJustLogged(_ entry: LogEntry) -> Bool {
        guard let item = entry.foodItem else { return false }
        return justLoggedKeys.contains("\(mealType.rawValue)|food:\(item.id.uuidString)")
    }

    private var mealSectionTitle: String {
        "Zuletzt zum \(AddFoodSheet.shortLabel(mealType))"
    }

    private func previousMealTitle(_ snapshot: MealLogSnapshot) -> String {
        if Calendar.current.isDateInYesterday(snapshot.sourceDate) {
            return "\(AddFoodSheet.shortLabel(mealType)) von gestern"
        }
        return "Letztes \(AddFoodSheet.shortLabel(mealType))"
    }

    private func mealSummary(_ entries: [LogEntry]) -> String {
        guard let first = entries.first else { return "" }
        let more = entries.count > 1 ? " +\(entries.count - 1)" : ""
        let kcal = entries.reduce(0) { $0 + $1.calories }
        return "\(first.foodName)\(more) · \(Energy.text(kcal))"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Verlauf filtern", selection: $scope) {
                ForEach(FoodHistoryScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityIdentifier("addfood.historyScope")

            List {
                if scope == .meal {
                    if let previousMeal {
                        Section("Schnell übernehmen") {
                            HistoryInsightRow(
                                icon: "arrow.uturn.backward.circle.fill",
                                title: previousMealTitle(previousMeal),
                                subtitle: mealSummary(previousMeal.entries),
                                actionLabel: "Übernehmen"
                            ) { onRepeatMeal(previousMeal) }
                            .accessibilityIdentifier("history.repeatPreviousMeal")
                        }
                    }

                    if let suggestedCombo {
                        Section("Passt oft zusammen") {
                            HistoryInsightRow(
                                icon: "sparkles",
                                title: suggestedCombo.foodNames.joined(separator: " + "),
                                subtitle: "\(suggestedCombo.count)× zum \(AddFoodSheet.shortLabel(mealType)) geloggt",
                                actionLabel: "Hinzufügen"
                            ) { onLogCombo(suggestedCombo) }
                            .accessibilityIdentifier("history.comboSuggestion")
                        }
                    }

                    if !suggestions.isEmpty {
                        Section("Oft zum \(AddFoodSheet.shortLabel(mealType))") {
                            ForEach(suggestions) { suggestion in
                                RecentLogRow(
                                    entry: suggestion.entry,
                                    onAdjust: suggestion.entry.foodItem.map { item in
                                        { onSelectFoodItem(item) }
                                    },
                                    onRepeat: { onRepeatLog(suggestion.entry) },
                                    isJustLogged: isJustLogged(suggestion.entry),
                                    contextText: "An \(suggestion.distinctDays) Tagen"
                                )
                            }
                        }
                    }
                }

                if scope == .favorites {
                    if favorites.isEmpty {
                        HistoryEmptyState(
                            icon: "star",
                            title: "Noch keine Favoriten",
                            message: "Markiere häufige Lebensmittel als Favorit, damit sie hier dauerhaft bereitstehen."
                        )
                    } else {
                        Section("Favoriten") {
                            ForEach(favorites) { item in
                                FoodItemRow(
                                    item: item,
                                    onQuickLog: { onQuickLog(item) },
                                    isJustLogged: justLoggedKeys.contains("\(mealType.rawValue)|food:\(item.id.uuidString)")
                                ) {
                                    onSelectFoodItem(item)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) { onDeleteItem(item) } label: {
                                        Label("Löschen", systemImage: "trash")
                                    }
                                    Button { onEditItem(item) } label: {
                                        Label("Bearbeiten", systemImage: "pencil")
                                    }
                                    .tint(Color.seaGlass)
                                }
                            }
                        }
                    }
                } else if recentEntries.isEmpty {
                    HistoryEmptyState(
                        icon: "clock.arrow.circlepath",
                        title: "Noch nichts geloggt",
                        message: scope == .meal
                            ? "Für diese Mahlzeit gibt es noch keinen Verlauf."
                            : "Dein Verlauf erscheint nach dem ersten Log."
                    )
                } else {
                    Section(scope == .meal ? mealSectionTitle : "Alle zuletzt geloggten") {
                        ForEach(recentEntries) { entry in
                            RecentLogRow(
                                entry: entry,
                                onAdjust: entry.foodItem.map { item in { onSelectFoodItem(item) } },
                                onRepeat: { onRepeatLog(entry) },
                                isJustLogged: isJustLogged(entry)
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .themedForm()
        }
    }
}

struct HistoryInsightRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let actionLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(width: 36, height: 36)
                    .background(Color.seaGlass.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.appBody).foregroundStyle(Color.textPrimary).lineLimit(1)
                    Text(subtitle).font(.appCaption).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(actionLabel)
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.seaGlass)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct HistoryEmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.appHeadline)
                .foregroundStyle(Color.textPrimary)
            Text(message)
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.vertical, 8)
    }
}
