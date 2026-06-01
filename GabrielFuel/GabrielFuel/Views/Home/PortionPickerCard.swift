import SwiftUI

/// The picker's output contract: which serving option is selected + the free-entered quantity.
/// The caller resolves grams (`option.gramEquivalent × quantity`) and totals.
struct PortionSelection: Equatable {
    var optionIndex: Int
    var quantity: Double
}

/// Unified portion picker used by all log-entry surfaces (local FoodItem picker,
/// OpenFoodFacts product picker, and the edit sheet). Lets the user pick any named
/// serving unit (g, Portion, Stück, …) and a free numeric quantity, with a live
/// gram-equivalent and recalculated totals.
struct PortionPickerCard: View {
    let source: PortionSource
    @Binding var selection: PortionSelection
    /// When true the quantity field grabs focus on appear (good for fresh logging).
    /// The edit sheet passes false so the keyboard doesn't pop over the form and
    /// bury controls like "Eintrag löschen".
    var autoFocus: Bool = true

    @State private var quantityText: String = ""
    @State private var didInit = false
    @FocusState private var quantityFocused: Bool

    private var option: ServingOption { source.option(at: selection.optionIndex) }
    private var quantity: Double { Double(quantityText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var grams: Double { option.gramEquivalent * quantity }
    private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(grams: grams)
    }
    /// Adaptive wheel presets for the selected unit (weights for g/ml, fractions for named servings).
    private var quantityPresets: [Double] { source.quantityPresets(forOptionAt: selection.optionIndex) }
    private var isBaseUnit: Bool { option.isBaseUnit }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("100 \(source.baseUnit) = \(Int(source.caloriesPer100)) kcal")
                    .font(.appCaption).foregroundStyle(Color.textSecondary)
                Spacer()
            }

            unitSelector

            HStack(spacing: 10) {
                TextField(isBaseUnit ? "100" : "1", text: $quantityText)
                    .keyboardType(.decimalPad)
                    .focused($quantityFocused)
                    .font(.appNumericLg)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.bgTertiary)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(quantityFocused ? Color.seaGlass : Color.clear, lineWidth: 1)
                            )
                    )
                Text(option.name)
                    .font(.appHeadline).foregroundStyle(Color.textSecondary)
            }

            if !isBaseUnit {
                Text("= \(formatGrams(grams)) \(source.baseUnit)")
                    .font(.appCaption).foregroundStyle(Color.textTertiary)
            }

            wheel

            totalsRow
        }
        .onChange(of: quantityText) { _, _ in selection.quantity = quantity }
        .onChange(of: selection.optionIndex) { oldIndex, newIndex in
            // On a user-initiated unit switch, preserve the actual food amount by
            // converting grams into the new unit (then snapping to its presets)
            // instead of resetting. So "150 g → Stück" logs the equivalent amount,
            // not "150 Stück". The `didInit` guard keeps seeding the picker from an
            // existing entry (which sets optionIndex) from clobbering the restored quantity.
            guard didInit else { return }
            quantityText = formatAmount(source.convertedQuantity(quantity, fromOptionAt: oldIndex, toOptionAt: newIndex))
        }
        .onAppear(perform: initialize)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { quantityFocused = false }
                    .font(.appHeadline).foregroundStyle(Color.seaGlass)
            }
        }
    }

    @ViewBuilder
    private var unitSelector: some View {
        if source.servingOptions.count <= 3 {
            Picker("Einheit", selection: $selection.optionIndex) {
                ForEach(source.servingOptions.indices, id: \.self) { i in
                    Text(source.servingOptions[i].name).tag(i)
                }
            }
            .pickerStyle(.segmented)
        } else {
            Menu {
                ForEach(source.servingOptions.indices, id: \.self) { i in
                    Button(source.servingOptions[i].name) { selection.optionIndex = i }
                }
            } label: {
                HStack {
                    Text("Einheit: \(option.name)").font(.appHeadline).foregroundStyle(Color.textPrimary)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.seaGlass)
                    Spacer()
                }
                .padding(.vertical, 8)
            }
        }
    }

    /// Primary quantity input: a wheel of unit-adaptive presets (weights for g/ml, fractions like
    /// 1/3 for named servings). The free-text field above stays available for exact entry.
    private var wheel: some View {
        Picker("Menge", selection: quantityIndexBinding) {
            ForEach(quantityPresets.indices, id: \.self) { i in
                Text(PortionSource.formatQuantity(quantityPresets[i])).tag(i)
            }
        }
        .pickerStyle(.wheel)
        .frame(height: 150)
        .clipped()
    }

    /// Bridges the wheel's integer selection to the free-text quantity: reads the preset nearest the
    /// current value, writes the chosen preset back as text (and dismisses the keyboard).
    private var quantityIndexBinding: Binding<Int> {
        Binding(
            get: { PortionSource.closestIndex(in: quantityPresets, to: quantity) },
            set: { i in
                guard quantityPresets.indices.contains(i) else { return }
                quantityText = formatAmount(quantityPresets[i])
                quantityFocused = false
            }
        )
    }

    private var totalsRow: some View {
        let t = totals
        return VStack(spacing: 8) {
            Text("\(Int(t.kcal).formatted()) kcal")
                .font(.appNumericLg).foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText()).animation(.easeInOut(duration: 0.2), value: t.kcal)
            HStack(spacing: 14) {
                macroChip("P", value: t.protein, color: Macro.protein.pair.fg)
                macroChip("KH", value: t.carbs, color: Macro.carbs.pair.fg)
                macroChip("F", value: t.fat, color: Macro.fat.pair.fg)
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 4)
    }

    @ViewBuilder
    private func macroChip(_ label: String, value: Double?, color: Color) -> some View {
        if let v = value {
            HStack(spacing: 4) {
                Text(label).font(.appPill).tracking(0.4).foregroundStyle(color.opacity(0.85))
                Text("\(Int(v))g").font(.appNumericSm).foregroundStyle(Color.textSecondary)
                    .contentTransition(.numericText()).animation(.easeInOut(duration: 0.2), value: v)
            }
        }
    }

    private func initialize() {
        guard !didInit else { return }
        didInit = true
        selection.optionIndex = min(max(selection.optionIndex, 0), max(source.servingOptions.count - 1, 0))
        if selection.quantity <= 0 { selection.quantity = 1 }
        quantityText = formatAmount(selection.quantity)
        // Auto-focus for immediate typing (suppressed in the edit sheet).
        if autoFocus {
            DispatchQueue.main.async { quantityFocused = true }
        }
    }

    private func formatAmount(_ v: Double) -> String {
        if v == floor(v) { return String(Int(v)) }
        return String(format: "%g", (v * 1000).rounded() / 1000)  // ≤3 decimals keeps "1/3" tidy as 0.333
    }
    private func formatGrams(_ v: Double) -> String { v == floor(v) ? String(Int(v)) : String(format: "%.1f", v) }
}
