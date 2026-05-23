import SwiftUI

/// Unified portion picker used by all three log-entry surfaces (local FoodItem
/// picker, OpenFoodFacts product picker, and the edit sheet). Emits a `factor`
/// Binding (multiplier on one portion); caller computes totals via
/// `source.totals(factor:)`.
///
/// Free numeric entry (decimal keyboard) is the primary input so users can log
/// exact amounts like 73 g. Quick-chips cover the common cases without typing.
struct PortionPickerCard: View {
    let source: PortionSource
    @Binding var factor: Double

    @State private var mode: Mode = .portion
    @State private var amountText: String = ""
    @State private var didInitialize = false
    @FocusState private var amountFocused: Bool

    enum Mode { case portion, grams }

    /// Quick-tap presets for portion mode (multipliers).
    private let portionQuickValues: [Double] = [0.5, 1, 1.5, 2]

    /// Quick-tap presets for grams mode, anchored to the portion size
    /// (½ portion, 1 portion, 2 portions) plus a round 100 reference.
    private var gramQuickValues: [Double] {
        let p = source.portionSize
        var set = Set<Double>([ (p * 0.5).rounded(), p.rounded(), (p * 2).rounded(), 100 ])
        set = set.filter { $0 > 0 }
        return set.sorted()
    }

    /// The numeric value the user typed, interpreted per `mode`.
    private var amount: Double {
        Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var quickValues: [Double] {
        mode == .portion ? portionQuickValues : gramQuickValues
    }

    private var currentTotals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(factor: factor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Per-portion reference so the user knows what "1 Portion" weighs/contains.
            HStack {
                Text("1 Portion = \(formatPortionSize()) · \(Int(source.kcalPerPortion)) kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                Spacer()
            }

            if source.allowsGramsMode {
                Picker("Einheit", selection: $mode) {
                    Text("Portion").tag(Mode.portion)
                    Text(source.portionUnit).tag(Mode.grams)
                }
                .pickerStyle(.segmented)
            }

            // Free numeric entry
            HStack(spacing: 10) {
                TextField(mode == .portion ? "1" : "\(Int(source.portionSize))", text: $amountText)
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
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
                                    .strokeBorder(amountFocused ? Color.seaGlass : Color.clear, lineWidth: 1)
                            )
                    )
                Text(mode == .portion ? "× Portion" : source.portionUnit)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textSecondary)
            }

            // Quick chips
            HStack(spacing: 8) {
                ForEach(quickValues, id: \.self) { v in
                    Button {
                        amountText = formatAmount(v)
                        amountFocused = false
                    } label: {
                        Text(quickLabel(v))
                            .font(.appPill).tracking(0.3)
                            .foregroundStyle(isSelected(v) ? .white : Color.seaGlass)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(isSelected(v) ? Color.seaGlass : Color.seaGlass.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            totalsRow
        }
        .onChange(of: amountText) { _, _ in syncFactor() }
        .onChange(of: mode) { _, newMode in handleModeChange(to: newMode) }
        .onAppear { initializeFromFactor() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { amountFocused = false }
                    .font(.appHeadline)
                    .foregroundStyle(Color.seaGlass)
            }
        }
    }

    // MARK: - Live preview

    private var totalsRow: some View {
        let t = currentTotals
        return VStack(spacing: 8) {
            Text("\(Int(t.kcal).formatted()) kcal")
                .font(.appNumericLg)
                .foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.2), value: t.kcal)
            HStack(spacing: 14) {
                macroChip("P", value: t.protein, color: Macro.protein.pair.fg)
                macroChip("KH", value: t.carbs, color: Macro.carbs.pair.fg)
                macroChip("F", value: t.fat, color: Macro.fat.pair.fg)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func macroChip(_ label: String, value: Double?, color: Color) -> some View {
        if let v = value {
            HStack(spacing: 4) {
                Text(label)
                    .font(.appPill).tracking(0.4)
                    .foregroundStyle(color.opacity(0.85))
                Text("\(Int(v))g")
                    .font(.appNumericSm)
                    .foregroundStyle(Color.textSecondary)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: v)
            }
        }
    }

    // MARK: - State sync

    private func syncFactor() {
        switch mode {
        case .portion:
            factor = amount
        case .grams:
            factor = source.portionSize > 0 ? amount / source.portionSize : 0
        }
    }

    /// Keep the *amount of food* constant when toggling units — only the unit
    /// the user reads it in changes.
    private func handleModeChange(to newMode: Mode) {
        switch newMode {
        case .grams:
            amountText = formatAmount(factor * source.portionSize)
        case .portion:
            amountText = formatAmount(factor)
        }
        syncFactor()
    }

    private func initializeFromFactor() {
        guard !didInitialize else { return }
        didInitialize = true
        let f = factor == 0 ? 1 : factor
        amountText = mode == .portion ? formatAmount(f) : formatAmount(f * source.portionSize)
        syncFactor()
    }

    private func isSelected(_ v: Double) -> Bool {
        abs(amount - v) < 0.001
    }

    // MARK: - Formatters

    private func formatAmount(_ v: Double) -> String {
        if v == floor(v) { return String(Int(v)) }
        return String(format: "%g", v)
    }

    private func quickLabel(_ v: Double) -> String {
        mode == .portion ? formatPortion(v) : "\(Int(v)) \(source.portionUnit)"
    }

    private func formatPortion(_ v: Double) -> String {
        if v == floor(v) { return "\(Int(v)) ×" }
        return String(format: "%g ×", v)
    }

    private func formatPortionSize() -> String {
        let size = source.portionSize
        let prettySize = size == floor(size) ? "\(Int(size))" : String(format: "%g", size)
        return "\(prettySize) \(source.portionUnit)"
    }
}
