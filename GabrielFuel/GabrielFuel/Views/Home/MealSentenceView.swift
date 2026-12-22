import SwiftUI

/// "2 Semmeln mit Butter und ein großer Kaffee": write (or dictate) a meal,
/// check the understood foods, log them all with one tap. Runs fully offline.
struct MealSentenceView: View {
    @Binding var text: String
    let mealType: MealType
    let date: Date
    let foodItems: [FoodItem]
    let recentIds: Set<UUID>
    let remembered: (FoodItem, MealType) -> (servings: Double, label: String?)?
    let onLog: ([FoodLogDraft], String) -> Void
    let onSearch: (String) -> Void

    /// What the user changed on a row. Keyed by item id, so it survives typing on.
    private struct Edit {
        var match: SearchResult?
        var optionIndex: Int?
        var quantity: Double?
        var isRemoved = false
    }

    @State private var resolver = MealSentenceResolver()
    @State private var items: [MealSentenceItem] = []
    @State private var edits: [String: Edit] = [:]
    @State private var editingItem: MealSentenceItem?
    @FocusState private var isFocused: Bool

    private static let examples = [
        "2 Semmeln mit Butter und ein großer Kaffee",
        "250 g Topfen mit Honig und eine Banane",
        "Gestern Abend Pizza Salami und ein Bier",
    ]

    // MARK: Derived

    private var visibleItems: [MealSentenceItem] {
        items.compactMap { item in
            guard let edit = edits[item.id] else { return item }
            if edit.isRemoved { return nil }
            var changed = item
            if let match = edit.match {
                changed = MealSentenceItem(
                    id: item.id, sourceText: item.sourceText, match: match,
                    alternatives: ([item.match].compactMap { $0 } + item.alternatives).filter { $0 != match },
                    meal: item.meal, dayOffset: item.dayOffset
                )
                changed.optionIndex = match.portionSource.defaultServingIndex
                changed.quantity = match.portionSource.defaultQuantity
            }
            if let index = edit.optionIndex, let quantity = edit.quantity {
                changed.optionIndex = index
                changed.quantity = quantity
                if changed.confidence == .guessedAmount { changed.confidence = .sure }
            }
            return changed
        }
    }

    private func day(for item: MealSentenceItem) -> Date {
        guard let offset = item.dayOffset else { return date }
        return Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: Date())) ?? date
    }

    private func kcal(_ item: MealSentenceItem) -> Double {
        guard let source = item.match?.portionSource else { return 0 }
        return source.totals(grams: source.option(at: item.optionIndex).gramEquivalent * item.quantity).kcal
    }

    private struct ItemGroup: Identifiable {
        let id: String
        let title: String
        var items: [MealSentenceItem]
    }

    /// One block per meal and day, in the order they were mentioned.
    private var groups: [ItemGroup] {
        var result: [ItemGroup] = []
        for item in visibleItems {
            let meal = item.meal ?? mealType
            var title = AddFoodSheet.shortLabel(meal)
            if item.dayOffset == -1 { title = "Gestern · \(title)" }
            if item.dayOffset == -2 { title = "Vorgestern · \(title)" }
            if let index = result.firstIndex(where: { $0.id == title }) {
                result[index].items.append(item)
            } else {
                result.append(ItemGroup(id: title, title: title, items: [item]))
            }
        }
        return result
    }

    // MARK: Actions

    private func refreshResolver() {
        resolver.updateHistory(localItems: foodItems, recentIds: recentIds) { item, meal in
            remembered(item, meal ?? mealType)
        }
        items = resolver.resolve(text)
    }

    private func draft(for item: MealSentenceItem) -> FoodLogDraft? {
        guard item.isLoggable, let match = item.match else { return nil }
        let source = match.portionSource
        let option = source.option(at: item.optionIndex)
        let grams = option.gramEquivalent * item.quantity
        let totals = source.totals(grams: grams)
        let micros = source.micros(grams: grams)
        var foodItem: FoodItem?, catalogFood: GenericFood?, product: OFFProduct?
        switch match {
        case .local(let item): foodItem = item
        case .generic(let food): catalogFood = food
        case .off(let found): product = found
        }
        return FoodLogDraft(
            foodItem: foodItem, catalogFood: catalogFood, offProduct: product,
            foodName: match.displayName, servings: item.quantity, servingLabel: option.name,
            calories: totals.kcal, protein: totals.protein, carbs: totals.carbs, fat: totals.fat,
            sugar: micros.sugar, fiber: micros.fiber, salt: micros.salt,
            mealType: item.meal ?? mealType, date: day(for: item)
        )
    }

    private func logAll() {
        // Resolve once more: a tap can beat the typing pause.
        items = resolver.resolve(text)
        let drafts = visibleItems.compactMap(draft)
        guard !drafts.isEmpty else { return }
        isFocused = false
        // Keep what was not understood, so it is not silently lost.
        let leftover = visibleItems.filter { $0.match == nil && !$0.isCalorieFree }.map(\.sourceText)
        onLog(drafts, drafts.count == 1 ? "\(drafts[0].foodName) hinzugefügt" : "\(drafts.count) Lebensmittel hinzugefügt")
        edits = [:]
        text = leftover.joined(separator: ", ")
    }

    // MARK: Body

    var body: some View {
        let shown = visibleItems
        let loggable = shown.filter(\.isLoggable)
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                inputCard(isUnderstood: !loggable.isEmpty)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    examplesCard
                } else {
                    ForEach(groups) { group in
                        groupCard(group)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs)
            .animation(AppMotion.responsive, value: shown)
            .animation(AppMotion.responsive, value: isFocused)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !loggable.isEmpty { logBar(loggable) }
        }
        .task(id: text) {
            // A short pause, so half-typed words don't flicker through the list.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            items = resolver.resolve(text)
        }
        .onChange(of: text) { old, new in
            // The return key finishes the sentence and opens the full list.
            guard new == old + "\n" else { return }
            text = old
            isFocused = false
        }
        .onAppear(perform: refreshResolver)
        .onChange(of: mealType) { refreshResolver() }
        .onChange(of: foodItems.count) { refreshResolver() }
        .sheet(item: $editingItem) { item in
            if let match = item.match {
                MealSentencePortionSheet(
                    match: match,
                    selection: PortionSelection(optionIndex: item.optionIndex, quantity: item.quantity)
                ) { selection in
                    edits[item.id, default: Edit()].optionIndex = selection.optionIndex
                    edits[item.id, default: Edit()].quantity = selection.quantity
                }
            }
        }
    }

    private func inputCard(isUnderstood: Bool) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.xs) {
            TextField("Was hast du gegessen?", text: $text, axis: .vertical)
                .font(.system(.title3, weight: .medium))
                .foregroundStyle(Color.textPrimary)
                .lineLimit(2...6)
                .focused($isFocused)
                .submitLabel(.done)
                .accessibilityIdentifier("sentence.input")
            if !text.isEmpty {
                Button {
                    text = ""
                    edits = [:]
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.textTertiary)
                        .minimumTapArea(visualSize: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Text löschen")
            }
        }
        .padding(AppSpacing.md)
        .premiumCard(cornerRadius: AppRadius.hero)
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                .strokeBorder(Color.seaGlass.opacity(isUnderstood ? 0.7 : (isFocused ? 0.35 : 0)), lineWidth: 1.2)
                .allowsHitTesting(false)
        )
        .shadow(color: Color.seaGlass.opacity(isUnderstood ? 0.22 : 0), radius: 14)
        .animation(AppMotion.responsive, value: isUnderstood)
    }

    private var examplesCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Zum Beispiel")
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
            ForEach(Self.examples, id: \.self) { example in
                Button { text = example } label: {
                    HStack(spacing: AppSpacing.sm) {
                        Text(example)
                            .font(.appBody)
                            .foregroundStyle(Color.textPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.textTertiary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressStyle())
            }
            Label("Diktieren geht auch: Mikrofon auf der Tastatur.", systemImage: "mic")
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
        }
        .padding(.horizontal, AppSpacing.xxs)
    }

    /// While typing, the keyboard leaves little room: one line per food, so the
    /// list still answers live. The full rows come back with the keyboard gone.
    @ViewBuilder
    private func groupCard(_ group: ItemGroup) -> some View {
        if isFocused {
            VStack(alignment: .leading, spacing: 0) {
                if group.title != AddFoodSheet.shortLabel(mealType) {
                    Text(group.title)
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
                ForEach(group.items) { compactRow($0) }
            }
            .padding(.horizontal, AppSpacing.xxs)
        } else {
            fullGroupCard(group)
        }
    }

    private func compactRow(_ item: MealSentenceItem) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: item.match == nil && !item.isCalorieFree ? "questionmark.circle"
                  : item.confidence == .sure ? "checkmark.circle.fill" : "questionmark.circle.fill")
                .foregroundStyle(item.match == nil && !item.isCalorieFree ? Color.textTertiary
                                 : item.confidence == .sure ? Color.seaGlassOnTint : Color.orange)
                .accessibilityHidden(true)
            Text(item.match?.displayName ?? item.sourceText)
                .foregroundStyle(item.match == nil ? Color.textSecondary : Color.textPrimary)
                .lineLimit(1)
            if item.match != nil {
                Text(Self.amountText(item))
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            Spacer(minLength: AppSpacing.xs)
            if item.match != nil || item.isCalorieFree {
                Text("\(Int(kcal(item).rounded()).formatted())")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.textPrimary)
                    .contentTransition(.numericText())
            }
        }
        .font(.appBody)
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }

    private func fullGroupCard(_ group: ItemGroup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(group.title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Text("\(Int(group.items.reduce(0) { $0 + kcal($1) }.rounded()).formatted()) kcal")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.textSecondary)
                    .contentTransition(.numericText())
            }
            .padding(.bottom, AppSpacing.xxs)
            ForEach(group.items) { item in
                row(item)
                if item.id != group.items.last?.id { Divider().overlay(Color.rule) }
            }
        }
        .padding(AppSpacing.md)
        .premiumCard()
    }

    // MARK: Rows

    @ViewBuilder
    private func row(_ item: MealSentenceItem) -> some View {
        if let match = item.match {
            HStack(spacing: AppSpacing.sm) {
                Button { editingItem = item } label: {
                    HStack(spacing: AppSpacing.sm) {
                        FoodThumbnail(foodName: match.displayName, size: 42, category: Self.category(match))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(match.displayName)
                                .font(.appBody.weight(.semibold))
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(Self.amountText(item))
                                .font(.appCaption)
                                .foregroundStyle(Color.textSecondary)
                            if let hint = hint(item) {
                                HStack(spacing: 4) {
                                    Image(systemName: "questionmark.circle.fill").foregroundStyle(Color.orange)
                                    Text(hint).foregroundStyle(Color.textPrimary)
                                }
                                .font(.appPill)
                            }
                        }
                        Spacer(minLength: AppSpacing.xs)
                        Text("\(Int(kcal(item).rounded()).formatted())")
                            .font(.appNumericSm)
                            .foregroundStyle(Color.textPrimary)
                            .contentTransition(.numericText())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PremiumPressStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(match.displayName), \(Self.amountText(item)), \(Int(kcal(item).rounded())) Kilokalorien"
                        + (hint(item).map { ", \($0)" } ?? "")
                )
                .accessibilityHint("Menge ändern")
                .accessibilityAddTraits(.isButton)
                rowMenu(item)
            }
            .padding(.vertical, 10)
        } else if item.isCalorieFree {
            HStack(spacing: AppSpacing.sm) {
                FoodThumbnail(foodName: item.sourceText, size: 42).accessibilityHidden(true)
                Text(item.sourceText).font(.appBody.weight(.semibold)).foregroundStyle(Color.textPrimary)
                Spacer()
                Text("0 kcal, wird nicht geloggt").font(.appCaption).foregroundStyle(Color.textSecondary)
            }
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: AppSpacing.sm) {
                Text("„\(item.sourceText)“ nicht gefunden")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                Spacer()
                Button("Suchen") { onSearch(item.sourceText) }
                    .font(.appBody.weight(.semibold))
                    .foregroundStyle(Color.seaGlassOnTint)
                    .frame(minHeight: 44)
            }
            .padding(.vertical, 4)
        }
    }

    private func hint(_ item: MealSentenceItem) -> String? {
        switch item.confidence {
        case .sure: return nil
        case .guessedAmount: return "Menge prüfen"
        case .unsure: return "Passt „\(item.sourceText)“?"
        }
    }

    private func rowMenu(_ item: MealSentenceItem) -> some View {
        Menu {
            if !item.alternatives.isEmpty {
                Section("Stattdessen") {
                    ForEach(item.alternatives) { alternative in
                        Button(alternative.displayName) { edits[item.id] = Edit(match: alternative) }
                    }
                }
            }
            Button("Anderes suchen", systemImage: "magnifyingglass") { onSearch(item.sourceText) }
            Button("Entfernen", systemImage: "trash", role: .destructive) {
                edits[item.id, default: Edit()].isRemoved = true
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Optionen für \(item.match?.displayName ?? item.sourceText)")
    }

    private static func category(_ match: SearchResult) -> String? {
        if case .generic(let food) = match { return food.category }
        return nil
    }

    private static let plurals = ["Portion": "Portionen", "Tasse": "Tassen", "Scheibe": "Scheiben", "Flasche": "Flaschen", "Dose": "Dosen"]

    /// "2 Stück · 100 g", "1½ Tasse · 300 g", or just "250 g".
    static func amountText(_ item: MealSentenceItem) -> String {
        guard let source = item.match?.portionSource else { return "" }
        let option = source.option(at: item.optionIndex)
        let grams = "\((option.gramEquivalent * item.quantity).formatted(.number.precision(.fractionLength(0...1)))) \(source.baseUnit)"
        if option.isBaseUnit { return grams }
        let whole = item.quantity.rounded(.down)
        let count: String
        if let glyph = PortionSource.fractionGlyph(item.quantity - whole) {
            count = (whole > 0 ? "\(Int(whole))" : "") + glyph
        } else {
            count = item.quantity.formatted(.number.precision(.fractionLength(0...2)))
        }
        let name = item.quantity > 1 ? plurals[option.name] ?? option.name : option.name
        return "\(count) \(name) · \(grams)"
    }

    private func logBar(_ loggable: [MealSentenceItem]) -> some View {
        let total = loggable.reduce(0) { $0 + kcal($1) }
        let days = Set(loggable.map(day))
        return VStack(spacing: 0) {
            if !isFocused, let only = days.first, days.count == 1 { DayImpactCard(addedKcal: total, date: only) }
            Button(action: logAll) {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "plus").font(.system(size: 16, weight: .bold))
                    Text(loggable.count == 1 ? "Hinzufügen" : "Alle \(loggable.count) hinzufügen").font(.appButton)
                    Spacer(minLength: AppSpacing.xs)
                    Text("\(Int(total.rounded()).formatted()) kcal")
                        .font(.appNumericSm)
                        .contentTransition(.numericText(value: total))
                }
                .foregroundStyle(Color.onAccent)
                .padding(.horizontal, 20)
                .frame(minHeight: isFocused ? 44 : 56)
                .tintedGlassAction(.seaGlass, cornerRadius: AppRadius.card)
            }
            .buttonStyle(PremiumPressStyle())
            .padding(.horizontal, AppSpacing.md)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .accessibilityIdentifier("sentence.add")
        }
        .background(Color.bgPrimary, ignoresSafeAreaEdges: .bottom)
        .animation(AppMotion.responsive, value: total)
    }
}

/// Adjusts the amount of one understood food before anything is logged.
private struct MealSentencePortionSheet: View {
    let match: SearchResult
    @State var selection: PortionSelection
    let onApply: (PortionSelection) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                PortionPickerCard(source: match.portionSource, selection: $selection)
                    .padding(AppSpacing.md)
                    .premiumCard()
                    .padding(AppSpacing.md)
            }
            .navigationTitle(match.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        onApply(selection)
                        dismiss()
                    }
                    .disabled(selection.quantity <= 0)
                    .accessibilityIdentifier("sentence.applyPortion")
                }
            }
        }
    }
}
