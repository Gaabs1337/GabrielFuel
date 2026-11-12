import SwiftUI
import SwiftData

/// Ranked search results ("Treffer"). Shown only while the query is non-empty;
/// the field itself and the OFF trigger live in `AddFoodSheet`.
struct SearchFoodView: View {
    @Bindable var viewModel: FoodDatabaseViewModel
    let isConnected: Bool
    /// One seamless ranked list routes every source through here.
    let onSelectResult: (SearchResult) -> Void
    let onCreateNew: () -> Void
    /// One-tap log of a saved food's remembered serving (the trailing "+").
    let onQuickLog: (FoodItem) -> Void
    /// One-tap log of a catalog food's default serving.
    let onQuickLogCatalog: (GenericFood) -> Void
    let justLoggedKeys: Set<String>
    let mealType: MealType
    /// Stage 10A: edit/delete callbacks let parent present FoodItemDetailView
    /// and a ConfirmSheet — replacing the deleted Lebensmittel tab's flows.
    let onEditItem: (FoodItem) -> Void
    let onDeleteItem: (FoodItem) -> Void

    private func isJustLogged(_ result: SearchResult) -> Bool {
        switch result {
        case .local(let item): return justLoggedKeys.contains("\(mealType.rawValue)|food:\(item.id.uuidString)")
        case .generic(let food): return justLoggedKeys.contains("\(mealType.rawValue)|catalog:\(food.id)")
        case .off: return false
        }
    }

    private func quickAdd(for result: SearchResult) -> (() -> Void)? {
        switch result {
        case .local(let item): return { onQuickLog(item) }
        case .generic(let food): return { onQuickLogCatalog(food) }
        case .off: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List {
                if !isConnected {
                    Label("Offline – gespeicherte Lebensmittel und Katalog verfügbar", systemImage: "wifi.slash")
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                        .listRowBackground(Color.seaGlassDim)
                }

                Section("Treffer") {
                    ForEach(viewModel.results) { result in
                        SearchResultRow(
                            result: result,
                            isJustLogged: isJustLogged(result),
                            onQuickAdd: quickAdd(for: result)
                        ) { onSelectResult(result) }
                    }
                    if viewModel.isSearchingOFF {
                        // Labelled loading so the wait reads as activity, not a freeze.
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Suche läuft…")
                                .font(.appCaption)
                                .foregroundStyle(Color.textSecondary)
                        }
                        OFFSkeletonRow()   // appended BELOW the instant local-first rows
                    } else if viewModel.results.isEmpty {
                        if let err = viewModel.offError {
                            Label(err, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.warningRed)
                                .font(.appCaption)
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Keine Treffer")
                                    .font(.appBody)
                                    .foregroundStyle(Color.textPrimary)
                                Text("Prüfe die Schreibweise oder lege das Lebensmittel selbst an.")
                                    .font(.appCaption)
                                    .foregroundStyle(Color.textSecondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // "Neu anlegen" CTA — always visible (replaces the deleted
                // Lebensmittel tab's toolbar "+" + empty-state button).
                Section {
                    Button(action: onCreateNew) {
                        Label(
                            viewModel.searchText.isEmpty
                                ? "Neu anlegen"
                                : "Neu anlegen: \"\(viewModel.searchText)\"",
                            systemImage: "plus.circle"
                        )
                        .foregroundStyle(Color.seaGlass)
                    }
                }
            }
        }
    }
}

/// A real historical log snapshot. The row itself opens amount adjustment when
/// the underlying FoodItem still exists; the trailing button repeats exactly what
/// is printed, including snapshot-only Quick-Adds.
struct RecentLogRow: View {
    let entry: LogEntry
    let onAdjust: (() -> Void)?
    let onRepeat: () -> Void
    var isJustLogged: Bool = false
    var contextText: String? = nil

    private var quantityText: String {
        let value = PortionSource.formatQuantity(entry.servings)
        return "\(value) \(entry.servingLabel ?? "Portion")"
    }

    private var timeText: String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(entry.date) {
            day = "Heute"
        } else if calendar.isDateInYesterday(entry.date) {
            day = "Gestern"
        } else {
            day = entry.date.formatted(.dateTime.day().month(.abbreviated))
        }
        return "\(day), \(AddFoodSheet.shortLabel(entry.mealType))"
    }

    private var rowContent: some View {
        HStack(spacing: 10) {
            FoodThumbnail(foodName: entry.foodName, mealContext: entry.mealType, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.foodName)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(quantityText), \(Int(entry.calories.rounded())) kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                Text(contextText ?? timeText)
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 10) {
            if let onAdjust {
                Button(action: onAdjust) {
                    rowContent
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(entry.foodName), \(quantityText), \(Int(entry.calories.rounded())) Kilokalorien")
                .accessibilityHint("Menge anpassen")
            } else {
                rowContent
                    .accessibilityHidden(true)
            }

            Button(action: onRepeat) {
                Image(systemName: isJustLogged ? "checkmark.circle.fill" : "arrow.clockwise.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.seaGlass)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isJustLogged ? "\(entry.foodName) hinzugefügt" : "\(entry.foodName) hinzufügen")
            .accessibilityHint(isJustLogged ? "" : "Loggt \(quantityText) sofort.")
        }
        .padding(.vertical, 2)
    }
}

struct FoodItemRow: View {
    let item: FoodItem
    /// When set, a trailing + logs the food's remembered serving immediately.
    var onQuickLog: (() -> Void)? = nil
    var isJustLogged = false
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.appBody)
                        Text(item.compactRowSubtitle)
                            .font(.appCaption).foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    if item.isFavorite {
                        Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textPrimary)

            if let onQuickLog {
                Button(action: onQuickLog) {
                    Image(systemName: isJustLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.seaGlass)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isJustLogged ? "\(item.name) hinzugefügt" : "\(item.name) hinzufügen")
            }
        }
    }
}

/// One seamless result row — identical styling for every source. ★ only for favorites.
struct SearchResultRow: View {
    let result: SearchResult
    var isJustLogged = false
    var onQuickAdd: (() -> Void)? = nil
    let onTap: () -> Void

    private var icon: String {
        switch result {
        case .generic(let g): return FoodIcon.symbol(category: g.category)
        case .local:          return FoodIcon.symbol(category: nil)
        case .off:            return FoodIcon.symbol(category: nil)
        }
    }
    private var kcalPer100: Int {
        switch result {
        case .generic(let g): return Int(g.kcal)
        case .local(let f):   return Int(f.caloriesPer100)
        case .off(let p):     return Int(p.caloriesPer100g)
        }
    }
    private var isFavorite: Bool { if case .local(let f) = result { return f.isFavorite }; return false }

    private var rowContent: some View {
        HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.seaGlass)
                    .frame(width: 34, height: 34)
                    .background(Color.seaGlass.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.displayName).font(.appBody)
                    Text("\(kcalPer100.formatted()) kcal / 100 \(result.baseUnit)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                    Text("\(result.dataInfo.label) · \(result.dataInfo.availableOffline ? "Offline" : "Online")")
                        .font(.appCaption)
                        .foregroundStyle(result.dataInfo.label == "Quelle fehlt" || result.dataInfo.label == "Prüfung offen" ? Color.warningRed : Color.textTertiary)
                }
                Spacer()
                if isFavorite { Image(systemName: "star.fill").foregroundStyle(Color.seaGlass).font(.appCaption) }
        }
        .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) { rowContent }
                .buttonStyle(.plain)
                .foregroundStyle(Color.textPrimary)

            if let onQuickAdd {
                Button(action: onQuickAdd) {
                    Image(systemName: isJustLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.seaGlass)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isJustLogged ? "\(result.displayName) hinzugefügt" : "\(result.displayName) hinzufügen")
            } else {
                Image(systemName: "chevron.right")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(Color.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("search.result.\(result.displayName)")
    }
}

/// Pulsing placeholder row shown while an OFF search is in flight.
struct OFFSkeletonRow: View {
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.themeBorder)
                .frame(width: 170, height: 12)
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.themeBorder.opacity(0.6))
                .frame(width: 90, height: 9)
        }
        .padding(.vertical, 4)
        .opacity(pulsing && !reduceMotion ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulsing)
        .onAppear { pulsing = !reduceMotion }
        .onDisappear { pulsing = false }
        .accessibilityHidden(true)
    }
}
