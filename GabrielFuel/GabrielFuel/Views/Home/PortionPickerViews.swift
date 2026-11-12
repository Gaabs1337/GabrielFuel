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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(foodItem.name).font(.appHeadline)
                        Text("100 \(source.baseUnit) = \(Int(source.caloriesPer100)) kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        FoodDataInfoView(info: SearchResult.local(foodItem).dataInfo)
                        if let microLine = MicroSummaryLine.text(
                            sugar: foodItem.sugarPer100, fiber: foodItem.fiberPer100, salt: foodItem.saltPer100
                        ) {
                            Text(microLine)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .premiumCard()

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
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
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
                    .disabled(!isValid)
                }
            }
        }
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
                    VStack(alignment: .leading, spacing: 4) {
                        Text(product.displayName).font(.appHeadline)
                        Text("100 \(source.baseUnit) = \(Int(source.caloriesPer100)) kcal")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        FoodDataInfoView(info: SearchResult.off(product).dataInfo)
                        if let microLine = MicroSummaryLine.text(
                            sugar: product.sugarPer100g, fiber: product.fiberPer100g, salt: product.saltPer100g
                        ) {
                            Text(microLine)
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .premiumCard()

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
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") {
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
                    .disabled(!isValid)
                }
            }
        }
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
