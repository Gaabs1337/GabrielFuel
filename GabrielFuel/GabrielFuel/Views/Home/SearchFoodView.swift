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
    /// "Nicht dabei?" shortcuts: scan the package barcode or photograph its label.
    var onScanBarcode: () -> Void = {}
    var onScanLabel: () -> Void = {}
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

    private var noHits: Bool {
        viewModel.results.isEmpty && !viewModel.isSearchingOFF && viewModel.offError == nil
    }

    private func notFoundSection<Header: View>(prominent: Bool, @ViewBuilder header: () -> Header) -> some View {
        Section {
            NotFoundActions(
                query: viewModel.searchText,
                prominent: prominent,
                onScanBarcode: onScanBarcode,
                onScanLabel: onScanLabel,
                onCreateNew: onCreateNew
            )
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        } header: {
            header()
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

                if noHits {
                    // Nothing found: the ways in go straight under the search
                    // field, where they stay visible above the keyboard.
                    notFoundSection(prominent: true) {
                        Text("Keine Treffer für „\(viewModel.searchText)“")
                            .accessibilityIdentifier("search.noResults")
                    }
                } else {
                    Section("Treffer") {
                        ForEach(viewModel.results) { result in
                            SearchResultRow(
                                result: result,
                                isJustLogged: isJustLogged(result),
                                onQuickAdd: quickAdd(for: result)
                            ) { onSelectResult(result) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if case .local(let item) = result {
                                    Button(role: .destructive) {
                                        onDeleteItem(item)
                                    } label: {
                                        Label("Löschen", systemImage: "trash")
                                    }
                                    Button {
                                        onEditItem(item)
                                    } label: {
                                        Label("Bearbeiten", systemImage: "pencil")
                                    }
                                    .tint(Color.seaGlass)
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if case .local(let item) = result {
                                    Button {
                                        item.isFavorite.toggle()
                                    } label: {
                                        Label(
                                            item.isFavorite ? "Kein Favorit" : "Favorit",
                                            systemImage: item.isFavorite ? "star.slash" : "star.fill"
                                        )
                                    }
                                    .tint(.yellow)
                                }
                            }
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
                        } else if viewModel.results.isEmpty, let err = viewModel.offError {
                            Label(err, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.warningRed)
                                .font(.appCaption)
                        }
                    }

                    // Always visible below the results: the three ways to get a
                    // missing food in, fastest first.
                    notFoundSection(prominent: viewModel.results.isEmpty && !viewModel.isSearchingOFF) {
                        Text("Nicht dabei?")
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

    private var category: String? {
        if case .generic(let g) = result { return g.category }
        return nil
    }
    private var kcalPer100: Int {
        switch result {
        case .generic(let g): return Int(g.kcal.rounded())
        case .local(let f):   return Int(f.caloriesPer100.rounded())
        case .off(let p):     return Int(p.caloriesPer100g.rounded())
        }
    }
    private var isFavorite: Bool { if case .local(let f) = result { return f.isFavorite }; return false }

    private var rowContent: some View {
        HStack(spacing: 12) {
                FoodThumbnail(foodName: result.displayName, size: 34, category: category)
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

/// Barcode, label photo or manual entry, so a missing food never dead-ends.
/// `prominent` (no results) shows big tiles; otherwise a compact row.
struct NotFoundActions: View {
    let query: String
    let prominent: Bool
    let onScanBarcode: () -> Void
    let onScanLabel: () -> Void
    let onCreateNew: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if prominent {
                Text("In 10 Sekunden drin: scanne den Barcode oder fotografiere die Nährwerttabelle.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
            HStack(spacing: 8) {
                tile("Barcode", icon: "barcode.viewfinder", id: "search.notFound.barcode", action: onScanBarcode)
                tile("Etikett", icon: "camera.viewfinder", id: "search.notFound.label", action: onScanLabel)
                tile("Selbst", icon: "square.and.pencil", id: "search.notFound.manual", action: onCreateNew)
            }
        }
    }

    private func tile(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: prominent ? 8 : 4) {
                Image(systemName: icon)
                    .font(.system(size: prominent ? 22 : 16, weight: .semibold))
                Text(title)
                    .font(.appCaption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.seaGlass)
            .frame(maxWidth: .infinity)
            .padding(.vertical, prominent ? 16 : 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.seaGlass.opacity(prominent ? 0.14 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.seaGlass.opacity(0.25), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(title == "Selbst" ? "Selbst anlegen: \(query)" : "\(title) scannen")
    }
}
