import SwiftUI
import SwiftData

struct PortionPickerView: View {
    let foodItem: FoodItem
    let catalogFood: GenericFood?
    let mealType: MealType
    let date: Date
    let onPrepare: ((FoodLogDraft) -> Void)?
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var selection: PortionSelection

    init(
        foodItem: FoodItem,
        mealType: MealType,
        date: Date,
        initialSelection: (optionIndex: Int, quantity: Double)? = nil,
        catalogFood: GenericFood? = nil,
        onPrepare: ((FoodLogDraft) -> Void)? = nil,
        onDone: @escaping () -> Void
    ) {
        self.foodItem = foodItem
        self.catalogFood = catalogFood
        self.mealType = mealType
        self.date = date
        self.onPrepare = onPrepare
        self.onDone = onDone
        // Seed the opening selection at frame 0 so the picker never starts mid-conversion
        // (which produced the "0.125 Handvoll" default when seeded racily in onAppear).
        // When a remembered last-used portion is supplied, open pre-filled at it instead.
        let src = PortionSource(foodItem: foodItem)
        let seed = initialSelection ?? (src.defaultServingIndex, src.defaultQuantity)
        _selection = State(initialValue: PortionSelection(
            optionIndex: seed.optionIndex,
            quantity: seed.quantity
        ))
    }

    private var source: PortionSource { PortionSource(foodItem: foodItem) }
    private var resolvedGrams: Double {
        source.option(at: selection.optionIndex).gramEquivalent * selection.quantity
    }
    private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(grams: resolvedGrams)
    }
    private var isValid: Bool { selection.quantity > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PortionFoodHeader(
                        name: foodItem.name,
                        category: catalogFood?.category,
                        per100: "100 \(source.baseUnit) = \(Int(source.caloriesPer100.rounded())) kcal",
                        alwaysShowDetails: SearchResult.local(foodItem).dataInfo.needsAttention
                    ) {
                        FoodDataInfoView(info: SearchResult.local(foodItem).dataInfo)
                        if let microLine = MicroSummaryLine.text(
                            sugar: foodItem.sugarPer100, fiber: foodItem.fiberPer100, salt: foodItem.saltPer100
                        ) {
                            Text(microLine)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }

                    PortionPickerCard(source: source, selection: $selection)
                        .padding(16)
                        .premiumCard()
                }
                .padding(16)
            }
            .navigationTitle("Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    DayImpactCard(addedKcal: isValid ? totals.kcal : 0, date: date)
                    AddPortionButton(kcal: totals.kcal, isEnabled: isValid, action: add)
                }
                .background(Color.bgPrimary, ignoresSafeAreaEdges: .bottom)
            }
        }
    }

    private func add() {
        guard isValid else { return }
        let opt = source.option(at: selection.optionIndex)
        let t = totals
        let m = source.micros(grams: resolvedGrams)
        let draft = FoodLogDraft(
            foodItem: catalogFood == nil ? foodItem : nil,
            catalogFood: catalogFood,
            foodName: foodItem.name,
            servings: selection.quantity,
            servingLabel: opt.name,
            calories: t.kcal,
            protein: t.protein,
            carbs: t.carbs,
            fat: t.fat,
            sugar: m.sugar,
            fiber: m.fiber,
            salt: m.salt,
            mealType: mealType,
            date: date
        )
        if let onPrepare {
            onPrepare(draft)
        } else {
            FoodLogger.logBatch(
                [draft],
                context: modelContext,
                healthKit: healthKitService,
                settings: modelContext.ensuredUserSettings(from: settings)
            )
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
        onDone()
    }
}

struct OFFPortionPickerView: View {
    let product: OFFProduct
    let mealType: MealType
    let date: Date
    let viewModel: FoodDatabaseViewModel
    let onPrepare: ((FoodLogDraft) -> Void)?
    /// Called after adding a portion with its kcal (drives the scanner's
    /// multi-scan selection toast). Cancelling never invokes this.
    let onDone: (Double) -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var settings: [UserSettings]
    @State private var selection: PortionSelection

    init(
        product: OFFProduct,
        mealType: MealType,
        date: Date,
        viewModel: FoodDatabaseViewModel,
        initialSelection: (optionIndex: Int, quantity: Double)? = nil,
        onPrepare: ((FoodLogDraft) -> Void)? = nil,
        onDone: @escaping (Double) -> Void
    ) {
        self.product = product
        self.mealType = mealType
        self.date = date
        self.viewModel = viewModel
        self.onPrepare = onPrepare
        self.onDone = onDone
        // Seed at frame 0 (see PortionPickerView) to avoid the racy "0.125" opening default.
        let src = PortionSource(offProduct: product)
        let seed = initialSelection ?? (src.defaultServingIndex, src.defaultQuantity)
        _selection = State(initialValue: PortionSelection(optionIndex: seed.optionIndex, quantity: seed.quantity))
    }

    private var source: PortionSource { PortionSource(offProduct: product) }
    private var resolvedGrams: Double {
        source.option(at: selection.optionIndex).gramEquivalent * selection.quantity
    }
    private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(grams: resolvedGrams)
    }
    private var isValid: Bool { selection.quantity > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PortionFoodHeader(
                        name: product.displayName,
                        category: nil,
                        per100: "100 \(source.baseUnit) = \(Int(source.caloriesPer100.rounded())) kcal",
                        alwaysShowDetails: SearchResult.off(product).dataInfo.needsAttention
                    ) {
                        FoodDataInfoView(info: SearchResult.off(product).dataInfo)
                        if let microLine = MicroSummaryLine.text(
                            sugar: product.sugarPer100g, fiber: product.fiberPer100g, salt: product.saltPer100g
                        ) {
                            Text(microLine)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }

                    PortionPickerCard(source: source, selection: $selection)
                        .padding(16)
                        .premiumCard()
                }
                .padding(16)
            }
            .navigationTitle("Portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    DayImpactCard(addedKcal: isValid ? totals.kcal : 0, date: date)
                    AddPortionButton(kcal: totals.kcal, isEnabled: isValid, action: add)
                }
                .background(Color.bgPrimary, ignoresSafeAreaEdges: .bottom)
            }
        }
    }

    private func add() {
        guard isValid else { return }
        let opt = source.option(at: selection.optionIndex)
        let t = totals
        let m = source.micros(grams: resolvedGrams)
        let draft = FoodLogDraft(
            offProduct: product,
            foodName: product.displayName,
            servings: selection.quantity,
            servingLabel: opt.name,
            calories: t.kcal,
            protein: t.protein,
            carbs: t.carbs,
            fat: t.fat,
            sugar: m.sugar,
            fiber: m.fiber,
            salt: m.salt,
            mealType: mealType,
            date: date
        )
        if let onPrepare {
            onPrepare(draft)
        } else {
            FoodLogger.logBatch(
                [draft],
                context: modelContext,
                healthKit: healthKitService,
                settings: modelContext.ensuredUserSettings(from: settings)
            )
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dismiss()
        onDone(t.kcal)
    }
}

struct FoodDataInfoView: View {
    let info: FoodDataInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(info.label) · \(info.detail)")
                .font(.appCaption)
                .foregroundStyle(info.label == "Quelle fehlt" || info.label == "Prüfung offen" ? Color.warningRed : Color.textSecondary)
            Text(info.availableOffline ? "Offline verfügbar" : "Für neue Suchen Internet nötig")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
            if let missing = info.missingNutrients {
                Label(missing, systemImage: "exclamationmark.triangle.fill")
                    .font(.appCaption)
                    .foregroundStyle(Color.warningRed)
            }
            if let note = info.note {
                Text(note).font(.appCaption).foregroundStyle(Color.textSecondary)
            }
            if let url = info.sourceURL {
                Link(info.label == "Schätzwert" ? "Rezeptur öffnen" : "Quelle öffnen", destination: url)
                    .font(.appCaption)
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - Premium logging chrome

/// Food identity at the top of the portion picker: a big emoji tile with a soft
/// glow, the name, the per-100 reference and any source details below.
struct PortionFoodHeader<Details: View>: View {
    let name: String
    let category: String?
    let per100: String
    /// Data-quality warnings must never hide behind the info button.
    var alwaysShowDetails: Bool = false
    @ViewBuilder var details: () -> Details
    @State private var showDetails = false
    @State private var pickingEmoji = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Button { pickingEmoji = true } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Circle()
                            .fill(Color.seaGlass.opacity(0.12))
                            .frame(width: 68, height: 68)
                            .blur(radius: 10)
                        FoodThumbnail(foodName: name, size: 60, category: category)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(Color.themeBorder.opacity(0.35), lineWidth: 0.5))
                        Image(systemName: "pencil")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color.bgPrimary)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.seaGlass))
                            .offset(x: -2, y: -2)
                    }
                }
                .buttonStyle(PremiumPressStyle())
                .accessibilityLabel("Emoji ändern")
                .accessibilityIdentifier("portion.emoji")
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.appTitle)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                    Text(per100)
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 0)
                if !alwaysShowDetails {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showDetails.toggle() }
                } label: {
                    Image(systemName: showDetails ? "info.circle.fill" : "info.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(showDetails ? Color.seaGlass : Color.textTertiary)
                        .minimumTapArea(visualSize: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showDetails ? "Quelle ausblenden" : "Quelle und Nährwertdetails")
                .accessibilityIdentifier("portion.info")
                }
            }
            if showDetails || alwaysShowDetails {
                VStack(alignment: .leading, spacing: 4) { details() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .premiumCard()
        .sheet(isPresented: $pickingEmoji) { FoodEmojiPickerSheet(foodName: name) }
    }
}

/// Live preview of what this portion does to today: the bar shows what is
/// already eaten plus a glowing segment for this portion, and the line below
/// says what is left afterwards.
struct DayImpactCard: View {
    let addedKcal: Double
    let date: Date

    @Query private var settings: [UserSettings]
    @Query private var entries: [LogEntry]

    init(addedKcal: Double, date: Date) {
        self.addedKcal = addedKcal
        self.date = date
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= start && $0.date < end })
    }

    private var goal: Double { settings.first?.dailyCalorieGoal ?? 0 }
    private var eaten: Double { entries.reduce(0) { $0 + $1.calories } }
    private var after: Double { eaten + addedKcal }
    private var remaining: Double { goal - after }
    private var isOver: Bool { goal > 0 && after > goal * 1.05 }

    var body: some View {
        if goal > 0 {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Calendar.current.isDateInToday(date) ? "HEUTE DANACH" : "TAG DANACH")
                        .font(.appPill)
                        .tracking(1.05)
                        .foregroundStyle(Color.textTertiary)
                    Spacer()
                    Text(remaining >= 0
                         ? "\(Int(remaining.rounded()).formatted()) kcal übrig"
                         : "\(Int((-remaining).rounded()).formatted()) kcal drüber")
                        .font(.appNumericSm)
                        .foregroundStyle(isOver ? Color.warningRed : Color.textPrimary)
                        .contentTransition(.numericText(value: remaining))
                }

                GeometryReader { geo in
                    let width = geo.size.width
                    let scale = max(goal, after)
                    let eatenW = width * CGFloat(min(eaten / scale, 1))
                    let addW = width * CGFloat(min(addedKcal / scale, 1 - eaten / scale))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.bgTertiary)
                        Capsule()
                            .fill(Color.textTertiary.opacity(0.55))
                            .frame(width: eatenW)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: isOver
                                        ? [Color.orange, Color.warningRed]
                                        : [Color.seaGlass.opacity(0.75), Color.seaGlass],
                                    startPoint: .leading, endPoint: .trailing
                                )
                            )
                            .frame(width: max(addW, addedKcal > 0 ? 6 : 0))
                            .shadow(color: (isOver ? Color.warningRed : Color.seaGlass).opacity(0.6), radius: 6)
                            .offset(x: eatenW)
                        if goal < scale {
                            // Goal marker when the portion pushes past it.
                            Rectangle()
                                .fill(Color.textPrimary.opacity(0.7))
                                .frame(width: 2, height: 14)
                                .offset(x: width * CGFloat(goal / scale) - 1)
                        }
                    }
                }
                .frame(height: 8)

                Text("\(Int(eaten.rounded()).formatted()) + \(Int(addedKcal.rounded()).formatted()) von \(Int(goal.rounded()).formatted()) kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .contentTransition(.numericText(value: after))
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.themeBorder.opacity(0.3)).frame(height: 0.5)
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: addedKcal)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(remaining >= 0
                ? "Danach noch \(Int(remaining.rounded())) Kilokalorien übrig"
                : "Danach \(Int((-remaining).rounded())) Kilokalorien über dem Ziel")
            .accessibilityIdentifier("portion.dayImpact")
        }
    }
}

/// Big glowing "Hinzufügen · 312 kcal" button pinned above the home indicator.
struct AddPortionButton: View {
    let kcal: Double
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                Text("Hinzufügen")
                    .font(.appHeadline)
                Spacer(minLength: 8)
                Text("\(Int(kcal.rounded()).formatted()) kcal")
                    .font(.appNumericSm)
                    .contentTransition(.numericText(value: kcal))
                    .opacity(0.9)
            }
            .foregroundStyle(Color.bgPrimary)
            .padding(.horizontal, 20)
            .frame(height: 56)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.seaGlass, Color.seaGlass.opacity(0.82)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .shadow(color: Color.seaGlass.opacity(isEnabled ? 0.45 : 0), radius: 14, y: 6)
            )
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(PremiumPressStyle())
        .disabled(!isEnabled)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: kcal)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .accessibilityLabel("Hinzufügen")
        .accessibilityValue("\(Int(kcal.rounded())) Kilokalorien")
        .accessibilityIdentifier("portion.add")
    }
}

extension FoodDataInfo {
    /// Missing source, pending review or missing nutrients: shown without a tap.
    var needsAttention: Bool {
        missingNutrients != nil || label == "Quelle fehlt" || label == "Prüfung offen"
    }
}
