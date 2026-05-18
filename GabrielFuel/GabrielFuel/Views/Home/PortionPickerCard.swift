import SwiftUI

/// Unified portion picker used by all three log-entry surfaces (local FoodItem
/// picker, OpenFoodFacts product picker, and the edit sheet). Replaces three
/// different ad-hoc text-field / stepper inputs and the awkward "Anzahl × 27 g"
/// math users had to do for products with non-100g portions.
///
/// Output: a `factor` Binding (multiplier on one portion). Caller computes totals
/// via `source.totals(factor:)`.
///
/// Internally, the wheel index is the source of truth — `factor` is recomputed
/// on every index change and on mode switches, snapping to the closest preset
/// value so iOS's Picker(.wheel) always has an exact tag match (otherwise it
/// silently desyncs from a non-listed Double).
struct PortionPickerCard: View {
    let source: PortionSource
    @Binding var factor: Double

    @State private var mode: Mode = .portion
    @State private var portionIndex: Int = 3
    @State private var gramIndex: Int = 0
    @State private var didInitialize = false

    enum Mode { case portion, grams }

    /// Hand-tuned portion multipliers. Covers "ein Viertel" through "10× Portionen"
    /// — anything weirder belongs in the edit-sheet text fields.
    private let portionValues: [Double] = [
        0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4, 5, 6, 8, 10
    ]
    /// Common gram amounts. Tight steps below 100g (where most ingredients live),
    /// looser steps above so the wheel doesn't drag forever.
    private let gramValues: [Int] = [
        5, 10, 15, 20, 25, 30, 35, 40, 50, 60, 75, 100, 125, 150, 175,
        200, 250, 300, 350, 400, 500, 750, 1000
    ]

    private var currentTotals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(factor: factor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Per-portion reference line so the user sees what "1× Portion"
            // actually weighs/contains before they spin the wheel.
            HStack {
                Text("1 Portion = \(formatPortionSize()) · \(Int(source.kcalPerPortion)) kcal")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                Spacer()
            }

            if source.allowsGramsMode {
                Picker("Einheit", selection: $mode) {
                    Text("Portion").tag(Mode.portion)
                    Text("\(source.portionUnit.capitalized)").tag(Mode.grams)
                }
                .pickerStyle(.segmented)
            }

            Group {
                if mode == .portion {
                    Picker("Menge", selection: $portionIndex) {
                        ForEach(portionValues.indices, id: \.self) { i in
                            Text(formatPortion(portionValues[i])).tag(i)
                        }
                    }
                    .pickerStyle(.wheel)
                } else {
                    Picker("Gramm", selection: $gramIndex) {
                        ForEach(gramValues.indices, id: \.self) { i in
                            Text("\(gramValues[i]) \(source.portionUnit)").tag(i)
                        }
                    }
                    .pickerStyle(.wheel)
                }
            }
            .frame(height: 140)
            .clipped()

            totalsRow
        }
        .onChange(of: portionIndex) { _, _ in syncFactor() }
        .onChange(of: gramIndex) { _, _ in syncFactor() }
        .onChange(of: mode) { _, newMode in handleModeChange(to: newMode) }
        .onAppear { initializeIndicesFromFactor() }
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

    /// Recomputes the external `factor` binding from whichever wheel index is
    /// currently active.
    private func syncFactor() {
        switch mode {
        case .portion:
            factor = portionValues[portionIndex]
        case .grams:
            factor = Double(gramValues[gramIndex]) / source.portionSize
        }
    }

    /// When the user toggles between Portion and Gramm we want the *amount of
    /// food* they've dialled in to stay the same — only the unit they read it
    /// in should change. Snap the other wheel to whichever preset comes closest
    /// to the current factor's equivalent.
    private func handleModeChange(to newMode: Mode) {
        switch newMode {
        case .grams:
            let targetGrams = factor * source.portionSize
            gramIndex = closestIndex(in: gramValues.map(Double.init), to: targetGrams)
        case .portion:
            let targetPortions = (Double(gramValues[gramIndex]) / source.portionSize)
            portionIndex = closestIndex(in: portionValues, to: targetPortions)
        }
        syncFactor()
    }

    private func initializeIndicesFromFactor() {
        guard !didInitialize else { return }
        didInitialize = true
        portionIndex = closestIndex(in: portionValues, to: factor)
        gramIndex = closestIndex(in: gramValues.map(Double.init), to: factor * source.portionSize)
        // Snap factor to the resolved preset so the wheel-shown value matches
        // the saved value precisely.
        syncFactor()
    }

    private func closestIndex(in arr: [Double], to target: Double) -> Int {
        var bestIdx = 0
        var bestDist = Double.infinity
        for (i, v) in arr.enumerated() {
            let d = abs(v - target)
            if d < bestDist { bestDist = d; bestIdx = i }
        }
        return bestIdx
    }

    // MARK: - Formatters

    private func formatPortion(_ v: Double) -> String {
        if v == floor(v) {
            return "\(Int(v)) ×"
        } else {
            // Strip trailing zeros so 0.5 reads as "0,5 ×" not "0,50 ×"
            return String(format: "%g ×", v)
        }
    }

    private func formatPortionSize() -> String {
        let size = source.portionSize
        let prettySize: String
        if size == floor(size) {
            prettySize = "\(Int(size))"
        } else {
            prettySize = String(format: "%g", size)
        }
        return "\(prettySize) \(source.portionUnit)"
    }
}
