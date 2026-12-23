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
///
/// Visual language: a centred, "instrument-panel" composition — composing digit wheels
/// in a recessed "machined well" with a glowing seaGlass centre band, a hero value
/// readout (tap to type), a sliding-pill unit selector, and macro stat-pills. Echoes the
/// Home weight stepper's glow vocabulary (seaGlass gradient + hairline + soft brand-tinted shadow).
struct PortionPickerCard: View {
    let source: PortionSource
    @Binding var selection: PortionSelection
    /// Retained for call-site compatibility; the picker is now keyboard-on-demand (no auto-focus),
    /// so the keyboard only appears when the user taps the hero number. Currently unused.
    var autoFocus: Bool = true

    @State private var quantityText: String = ""
    @State private var didInit = false
    /// True only while the user is typing an exact value into the hero field (keyboard up).
    @State private var editing = false
    @FocusState private var quantityFocused: Bool
    @Namespace private var unitSelNS

    init(source: PortionSource, selection: Binding<PortionSelection>, autoFocus: Bool = true) {
        self.source = source
        self._selection = selection
        self.autoFocus = autoFocus
        // Seed the hero text from the bound selection at init so the wheel's drums open already
        // centred on the real opening amount. Leaving it "" let `quantity` read 0 for the first
        // frame, which made the drums visibly spin up from 0 on every open.
        let opening = selection.wrappedValue
        let seed = opening.quantity > 0
            ? opening.quantity
            : (source.option(at: opening.optionIndex).isBaseUnit ? 100 : 1)
        _quantityText = State(initialValue: PortionPickerCard.formatAmountString(seed))
    }

    private var option: ServingOption { source.option(at: selection.optionIndex) }
    private var quantity: Double { Double(quantityText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var grams: Double { option.gramEquivalent * quantity }
    private var totals: (kcal: Double, protein: Double?, carbs: Double?, fat: Double?) {
        source.totals(grams: grams)
    }
    private var isBaseUnit: Bool { option.isBaseUnit }

    var body: some View {
        VStack(spacing: 18) {
            referencePill
            unitSelector
            heroReadout
            quantityInput
            totalsRow
        }
        .onChange(of: quantityText) { _, _ in selection.quantity = quantity }
        .onChange(of: quantityFocused) { _, focused in
            if !focused { editing = false; commitTypedValue() }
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

    // MARK: - Quantity input (composing wheel)

    private var quantityInput: some View {
        WheelPicker(
            wheelSet: source.wheelSet(forOptionAt: selection.optionIndex),
            value: quantityBinding,
            isExternalEditing: editing,
            onInteract: { if quantityFocused { quantityFocused = false } }
        )
        // A unit switch flips the column set (e.g. 3 gram digits ⟷ whole+fraction). Tying the
        // wheel's identity to the unit means a switch tears the old wheel down and builds a fresh
        // one — already seeded with the correct column count and centred rows from `init`. Without
        // this, a *single* WheelPicker reshaped its `ForEach(columns)` 2⟷3 in place while `selected`
        // resized and `binding(forColumn:)` briefly returned nil, all interpolated by the selector's
        // `withAnimation(.spring)`. That transient column/state mismatch feeding `.scrollPosition` +
        // `.scrollTransition` was the AttributeGraph commit loop that hung the app (0x8BADF00D).
        .id(selection.optionIndex)
        // Keep the identity swap instantaneous (no cross-fade) so the rebuild reads as "opened here".
        // The selector pill still slides via its own matchedGeometryEffect.
        .animation(nil, value: selection.optionIndex)
    }

    /// Bridges a continuous picker value to the free-text quantity: reads the current amount,
    /// writes a scrolled value back as text. Used by the wheel.
    private var quantityBinding: Binding<Double> {
        Binding(get: { quantity }, set: { quantityText = formatAmount($0) })
    }

    // MARK: - Reference eyebrow

    /// A centred per-100 reference pill — quiet "spec sheet" eyebrow above the controls.
    private var referencePill: some View {
        Text("100 \(source.baseUnit) · \(Int(source.caloriesPer100.rounded())) kcal")
            .font(.appPill).tracking(0.8)
            .foregroundStyle(Color.textSecondary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.bgTertiary.opacity(0.6)))
            .frame(maxWidth: .infinity)
    }

    // MARK: - Unit selector

    @ViewBuilder
    private var unitSelector: some View {
        if source.servingOptions.count <= 3 {
            HStack(spacing: 4) {
                ForEach(source.servingOptions.indices, id: \.self) { i in
                    let selected = i == selection.optionIndex
                    Button {
                        switchUnit(to: i)
                    } label: {
                        Text(source.servingOptions[i].name)
                            .font(.appHeadline)
                            .foregroundStyle(selected ? Color.textPrimary : Color.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(LinearGradient(
                                            colors: [Color.seaGlass.opacity(0.30), Color.seaGlass.opacity(0.16)],
                                            startPoint: .top, endPoint: .bottom))
                                        .overlay(Capsule().strokeBorder(Color.seaGlass.opacity(0.45), lineWidth: 0.75))
                                        .shadow(color: Color.seaGlass.opacity(0.28), radius: 7, y: 2)
                                        .matchedGeometryEffect(id: "unitSel", in: unitSelNS)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(Capsule().fill(Color.bgTertiary.opacity(0.5)))
        } else {
            Menu {
                ForEach(source.servingOptions.indices, id: \.self) { i in
                    Button(source.servingOptions[i].name) { switchUnit(to: i) }
                }
            } label: {
                HStack {
                    Text("Einheit").font(.appCaption).foregroundStyle(Color.textTertiary)
                    Spacer()
                    Text(option.name).font(.appHeadline).foregroundStyle(Color.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(Color.seaGlass)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.bgTertiary.opacity(0.5))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
                )
            }
        }
    }

    // MARK: - Hero value readout

    /// The big quantity readout. By default it shows the composed value ("137", "1½") and is a
    /// tap target that summons the keyboard for exact entry (keyboard-on-demand). While editing it
    /// becomes a decimal field with a seaGlass underline; "Fertig" or tap-away dismisses it.
    private var heroReadout: some View {
        VStack(spacing: 8) {
            ZStack {
                if editing {
                    TextField(isBaseUnit ? "100" : "1", text: $quantityText)
                        .keyboardType(.decimalPad)
                        .focused($quantityFocused)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 220)
                        .overlay(alignment: .bottom) {
                            Capsule()
                                .fill(Color.seaGlass)
                                .frame(width: 46, height: 2.5)
                                .shadow(color: Color.seaGlass.opacity(0.6), radius: 5)
                                .offset(y: 7)
                        }
                } else {
                    Text(heroDisplayText)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: startEditing)
                        .contentTransition(.numericText())
                }
            }
            .font(.system(size: 46, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(Color.textPrimary)
            .frame(height: 54)
            // A reliable, always-visible dismiss affordance while typing. The system keyboard
            // toolbar (`.toolbar(.keyboard)`) is declared below but doesn't render reliably when
            // attached this deep inside the parent's NavigationStack/ScrollView, so this in-card
            // "Fertig" pill — sitting above the keyboard next to the number — is the primary way
            // to close the decimal pad (which has no Return key).
            .overlay(alignment: .trailing) {
                if editing {
                    Button("Fertig") { quantityFocused = false }
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.seaGlass)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color.seaGlass.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(Color.seaGlass.opacity(0.35), lineWidth: 0.75))
                        .padding(.trailing, 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
            .animation(.easeOut(duration: 0.18), value: editing)

            HStack(spacing: 7) {
                Text(option.name)
                    .font(.appHeadline).foregroundStyle(Color.seaGlass)
                if !isBaseUnit {
                    Text("· \(formatGrams(grams)) \(source.baseUnit)")
                        .font(.appCaption).foregroundStyle(Color.textTertiary)
                        .contentTransition(.numericText())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Menge")
        .accessibilityValue(formatAmount(quantity))
        .accessibilityIdentifier("portion.quantity")
    }

    /// The composed value as shown on the hero when not editing: a plain number for grams,
    /// a whole+glyph label ("1½", "⅓") for named servings.
    private var heroDisplayText: String {
        isBaseUnit ? formatAmount(quantity) : servingHeroLabel(quantity)
    }

    private func servingHeroLabel(_ v: Double) -> String {
        let whole = Int(floor(v + 1e-9))
        let frac = v - Double(whole)
        if let glyph = PortionSource.fractionGlyph(frac) {
            return whole == 0 ? glyph : "\(whole)\(glyph)"
        }
        return frac > 1e-9 ? formatAmount(v) : "\(whole)"
    }

    // MARK: - Totals

    private var totalsRow: some View {
        let t = totals
        return VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(Int(t.kcal.rounded()).formatted())")
                    .font(.appNumericLg).foregroundStyle(Color.textPrimary)
                    .contentTransition(.numericText()).animation(.easeInOut(duration: 0.2), value: t.kcal)
                Text("kcal")
                    .font(.appHeadline).foregroundStyle(Color.textSecondary)
            }
            HStack(spacing: 8) {
                macroChip("P", value: t.protein, color: Macro.protein.pair.fg)
                macroChip("KH", value: t.carbs, color: Macro.carbs.pair.fg)
                macroChip("F", value: t.fat, color: Macro.fat.pair.fg)
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 2)
    }

    @ViewBuilder
    private func macroChip(_ label: String, value: Double?, color: Color) -> some View {
        if let v = value {
            VStack(spacing: 1) {
                Text("\(Int(v))g")
                    .font(.appNumericSm).foregroundStyle(Color.textPrimary)
                    .contentTransition(.numericText()).animation(.easeInOut(duration: 0.2), value: v)
                Text(label)
                    .font(.appPill).tracking(0.5).foregroundStyle(color.opacity(0.9))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(color.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(color.opacity(0.16), lineWidth: 0.5))
            )
        }
    }

    // MARK: - Unit switching

    /// User-initiated unit switch. Convert the amount into the new unit *before* flipping the
    /// option, so the wheel — which rebuilds fresh on a unit change (`.id(optionIndex)`) — seeds
    /// from the converted value rather than the stale pre-switch one. Both writes happen in one
    /// synchronous action, so SwiftUI batches them into a single render and the new wheel opens
    /// already centred on the right rows.
    ///
    /// Previously the conversion lived in `.onChange(of: optionIndex)`, which fires *after* the
    /// rebuild has already seeded from the old value: switching 100 g → Stück seeded the named
    /// wheel with "100", which clamped to its max (20 Stück) and stuck — then switching back read
    /// 20 Stück → 600 g. Converting up-front removes that race entirely.
    private func switchUnit(to newIndex: Int) {
        guard didInit, newIndex != selection.optionIndex else { return }
        let priorGrams = quantity * source.option(at: selection.optionIndex).gramEquivalent
        let toEquiv = source.option(at: newIndex).gramEquivalent
        let converted: Double
        if toEquiv > 0 {
            let raw = priorGrams / toEquiv
            let ws = source.wheelSet(forOptionAt: newIndex)
            let snapped = ws.value(forIndices: ws.indices(for: raw))
            // Keep values above the wheel ceiling (e.g. 1500 ml) instead of clamping them down.
            converted = raw > ws.maxValue ? raw : snapped
        } else {
            converted = quantity
        }
        quantityText = formatAmount(converted)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            selection.optionIndex = newIndex
        }
    }

    // MARK: - Lifecycle & formatting

    private func initialize() {
        guard !didInit else { return }
        didInit = true
        selection.optionIndex = min(max(selection.optionIndex, 0), max(source.servingOptions.count - 1, 0))
        if selection.quantity <= 0 { selection.quantity = option.isBaseUnit ? 100 : 1 }
        quantityText = formatAmount(selection.quantity)
        // Keyboard-on-demand: no auto-focus. The keyboard appears only when the user taps the
        // hero number, so it never buries the wheel/ruler or the sheet's controls on open.
    }

    /// Begin exact keyboard entry: seed the field with the raw number and raise the keyboard.
    private func startEditing() {
        quantityText = formatAmount(quantity)
        editing = true
        DispatchQueue.main.async { quantityFocused = true }
    }

    /// Preserve the user's exact typed value (including >999 g or decimals like 1.4)
    /// while normalizing invalid/empty input back to a valid positive quantity.
    private func commitTypedValue() {
        let clamped = max(0.01, min(quantity, 10_000))
        quantityText = formatAmount(clamped)
    }

    private static func formatAmountString(_ v: Double) -> String {
        if v == floor(v) { return String(Int(v)) }
        return String(format: "%g", (v * 1000).rounded() / 1000)  // ≤3 decimals keeps "1/3" tidy as 0.333
    }
    private func formatAmount(_ v: Double) -> String { Self.formatAmountString(v) }
    private func formatGrams(_ v: Double) -> String { v == floor(v) ? String(Int(v)) : String(format: "%.1f", v) }
}

/// A YAZIO-style composing wheel: 2–3 vertical drums whose centred picks **sum** to an exact
/// quantity (grams = hundreds + tens + ones; a named serving = whole + fraction). Set in a
/// recessed "machined well" with a seaGlass centre band, drum-curved rows that fade
/// and tilt toward the edges, and per-row selection haptics. No keyboard required for any value.
private struct WheelPicker: View {
    let wheelSet: WheelSet
    @Binding var value: Double
    /// True while the parent's keyboard field owns the quantity; prevents programmatic
    /// drum recentering from dismissing the keyboard or clamping values > 999 / off-grid.
    var isExternalEditing: Bool = false
    /// Fired when the user scrolls a drum (used by the parent to dismiss the keyboard).
    var onInteract: () -> Void = {}

    /// Per-column centred index (Int? to satisfy `scrollPosition`). Seeded from `value` at init so
    /// the drums open already centred on the right rows (no first-frame jump).
    @State private var selected: [Int?]
    @State private var lastSyncedSelected: [Int?]

    private let itemHeight: CGFloat = 44
    private let visibleRows = 5
    private var viewportHeight: CGFloat { itemHeight * CGFloat(visibleRows) }
    private var verticalInset: CGFloat { (viewportHeight - itemHeight) / 2 }

    init(
        wheelSet: WheelSet,
        value: Binding<Double>,
        isExternalEditing: Bool = false,
        onInteract: @escaping () -> Void = {}
    ) {
        self.wheelSet = wheelSet
        self._value = value
        self.isExternalEditing = isExternalEditing
        self.onInteract = onInteract
        let initial = wheelSet.indices(for: value.wrappedValue).map { Optional($0) }
        _selected = State(initialValue: initial)
        _lastSyncedSelected = State(initialValue: initial)
    }

    var body: some View {
        ZStack {
            HStack(spacing: 4) {
                ForEach(wheelSet.columns.indices, id: \.self) { col in
                    column(col)
                }
            }
            .mask(verticalFade)

            centreBand
        }
        .frame(height: viewportHeight)
        .frame(maxWidth: .infinity)
        .background(innerWell)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(6)
        .background(outerShell)
        .onChange(of: selected) { _, new in
            // Ignore programmatic drum updates triggered by typing or unit switching.
            if new == lastSyncedSelected { return }
            lastSyncedSelected = new
            let composed = wheelSet.value(forIndices: new.map { $0 ?? 0 })
            if abs(composed - value) > 1e-6 {
                onInteract()
                value = composed
            }
        }
        .onChange(of: value) { _, newValue in
            // Pull-down: re-centre the drums when the value changes from elsewhere (typing, unit
            // switch). Record `lastSyncedSelected` first so `.onChange(of: selected)` knows
            // this change was programmatic and never overwrites free-typed values (>999 or decimals).
            let target = wheelSet.indices(for: newValue).map { Optional($0) }
            if target != selected {
                lastSyncedSelected = target
                selected = target
            }
        }
        .onChange(of: wheelSet) { _, newSet in
            // Unit switch changed the column set (grams ⟷ whole/fraction): rebuild from the value.
            let target = newSet.indices(for: value).map { Optional($0) }
            lastSyncedSelected = target
            selected = target
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    // MARK: Columns

    private func column(_ col: Int) -> some View {
        let values = wheelSet.columns[col]
        // LazyVStack: only the handful of *visible* rows materialise and run the (expensive)
        // `.scrollTransition` (opacity/scale/rotation3DEffect) per scroll frame. An eager VStack
        // ran that 3-D transform on ALL ~10–21 rows × 3 columns every frame, pegging the main
        // thread until the watchdog killed the app (0x8BADF00D hang). `scrollTo` still reaches
        // any row in a lazy stack — it materialises rows along the way.
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(values.indices, id: \.self) { idx in
                        Text(Self.label(values[idx]))
                            .font(.system(size: 23, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: itemHeight)
                            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                let p = max(-1, min(1, Double(phase.value)))
                                return content
                                    .opacity(1 - abs(p) * 0.62)
                                    .scaleEffect(1 - abs(p) * 0.16)
                                    .rotation3DEffect(.degrees(p * -38), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                            }
                            .id(idx)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: binding(forColumn: col))
            .contentMargins(.vertical, verticalInset, for: .scrollContent)
            .frame(maxWidth: .infinity)
            .onAppear {
                // `.scrollPosition(id:)` doesn't reliably apply a non-zero *initial* value on first
                // appear — the drum rests at the top (index 0) even though `selected` is seeded to the
                // opening row, leaving the wheel showing "0" while the hero/total read the real amount.
                // Once the scroll view has laid out, snap the seeded row to centre (no animation, so it
                // reads as "opened here"). Post-appear changes (typing, unit switch) already re-centre
                // via `.scrollPosition`, so this only covers the first frame.
                guard let target = (col < selected.count ? selected[col] : nil) else { return }
                DispatchQueue.main.async { proxy.scrollTo(target, anchor: .center) }
            }
        }
    }

    private func binding(forColumn col: Int) -> Binding<Int?> {
        Binding(
            get: { col < selected.count ? selected[col] : nil },
            set: { if col < selected.count { selected[col] = $0 } }
        )
    }

    /// Drum row label: a fraction glyph (⅛ ¼ …) when applicable, otherwise an integer ("100", "7").
    private static func label(_ v: Double) -> String {
        if let glyph = PortionSource.fractionGlyph(v) { return glyph }
        if v == v.rounded() { return String(Int(v)) }
        return String(format: "%g", v)
    }

    // MARK: Chrome

    private var verticalFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0.0),
            .init(color: .black, location: 0.22),
            .init(color: .black, location: 0.78),
            .init(color: .clear, location: 1.0)
        ], startPoint: .top, endPoint: .bottom)
    }

    /// The seaGlass selection band marking the centre row, with the app's signature soft glow.
    private var centreBand: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(LinearGradient(
                colors: [Color.seaGlass.opacity(0.16), Color.seaGlass.opacity(0.05)],
                startPoint: .top, endPoint: .bottom))
            .overlay(
                VStack {
                    Rectangle().fill(Color.seaGlass.opacity(0.55)).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(Color.seaGlass.opacity(0.55)).frame(height: 1)
                }
            )
            .frame(height: itemHeight)
            .padding(.horizontal, 8)
            .shadow(color: Color.seaGlass.opacity(0.22), radius: 16)
            .allowsHitTesting(false)
    }

    /// Recessed dark well the drums sit in (inner shadow gives physical depth).
    private var innerWell: some View {
        let wellFill = Color(UIColor.adaptive(light: "E4E4EA", dark: "0A0A0A"))
        return RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(wellFill.shadow(.inner(color: .black.opacity(0.45), radius: 6, y: 1)))
    }

    /// Outer bezel (the "tray" the well is machined into) — completes the double-bezel.
    private var outerShell: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color.primary.opacity(0.025))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }
}
