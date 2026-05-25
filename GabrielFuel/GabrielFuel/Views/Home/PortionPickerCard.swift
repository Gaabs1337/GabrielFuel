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
    private var quickValues: [Double] {
        isBaseUnit ? [50, 100, 150] : [0.5, 1, 2]
    }
    private var isBaseUnit: Bool { option.gramEquivalent == 1 }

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

            HStack(spacing: 8) {
                ForEach(quickValues, id: \.self) { v in
                    Button {
                        quantityText = formatAmount(v)
                        quantityFocused = false
                    } label: {
                        Text(quickLabel(v))
                            .font(.appPill).tracking(0.3)
                            .foregroundStyle(isSelected(v) ? .white : Color.seaGlass)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Capsule().fill(isSelected(v) ? Color.seaGlass : Color.seaGlass.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }

            totalsRow
        }
        .onChange(of: quantityText) { _, _ in selection.quantity = quantity }
        .onChange(of: selection.optionIndex) { _, newIndex in
            // On a user-initiated unit switch, reset the quantity to a sensible
            // default for the new unit (100 for the g/ml base, 1 for a named
            // serving). Without this, typing "150" in grams then switching to
            // "Stück" would silently log 150 Stück. The `didInit` guard keeps
            // seeding the picker from an existing entry (which sets optionIndex)
            // from clobbering the restored quantity.
            guard didInit else { return }
            quantityText = source.option(at: newIndex).gramEquivalent == 1 ? "100" : "1"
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

    private func isSelected(_ v: Double) -> Bool { abs(quantity - v) < 0.0001 }
    private func formatAmount(_ v: Double) -> String { v == floor(v) ? String(Int(v)) : String(format: "%g", v) }
    private func formatGrams(_ v: Double) -> String { v == floor(v) ? String(Int(v)) : String(format: "%.1f", v) }
    private func quickLabel(_ v: Double) -> String { isBaseUnit ? "\(Int(v)) \(source.baseUnit)" : formatAmount(v) + " ×" }
}
