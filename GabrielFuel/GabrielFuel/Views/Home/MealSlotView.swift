import SwiftUI

struct MealSlotView: View {
    let mealType: MealType
    let entries: [LogEntry]
    let useKJ: Bool
    let onAdd: () -> Void
    let onDelete: (LogEntry) -> Void
    let onEdit: (LogEntry) -> Void
    let onDuplicate: (LogEntry) -> Void
    let onMove: (LogEntry, MealType) -> Void
    /// Saves the slot's current entries as a reusable Mahlzeit (meal template).
    var onSaveAsMeal: (() -> Void)? = nil
    /// One-tap repeat of yesterday's same slot ("Gestern: Haferflocken +2 · 595 kcal").
    /// Only rendered while the slot is empty; nil hides the row entirely.
    var yesterdayHint: String? = nil
    var onCopyYesterday: (() -> Void)? = nil
    /// The one row currently swiped open across all slots (nil = none).
    var openRowID: Binding<UUID?> = .constant(nil)
    /// Called while a row swipe is in progress, so Home skips its day swipe.
    var onRowSwipe: () -> Void = {}

    /// Calorie budget for this slot (share of the daily goal); nil hides the bar.
    var mealTarget: Double? = nil

    /// Collapsed cards show only the icon stack, progress and total. Remembered
    /// per slot. UI tests start expanded so every row stays reachable.
    @AppStorage private var isExpanded: Bool
    @State private var emojiTarget: EmojiPickTarget?

    init(
        mealType: MealType,
        entries: [LogEntry],
        useKJ: Bool,
        mealTarget: Double? = nil,
        onAdd: @escaping () -> Void,
        onDelete: @escaping (LogEntry) -> Void,
        onEdit: @escaping (LogEntry) -> Void,
        onDuplicate: @escaping (LogEntry) -> Void,
        onMove: @escaping (LogEntry, MealType) -> Void,
        onSaveAsMeal: (() -> Void)? = nil,
        yesterdayHint: String? = nil,
        onCopyYesterday: (() -> Void)? = nil,
        openRowID: Binding<UUID?> = .constant(nil),
        onRowSwipe: @escaping () -> Void = {}
    ) {
        self.mealType = mealType
        self.entries = entries
        self.useKJ = useKJ
        self.mealTarget = mealTarget
        self.onAdd = onAdd
        self.onDelete = onDelete
        self.onEdit = onEdit
        self.onDuplicate = onDuplicate
        self.onMove = onMove
        self.onSaveAsMeal = onSaveAsMeal
        self.yesterdayHint = yesterdayHint
        self.onCopyYesterday = onCopyYesterday
        self.openRowID = openRowID
        self.onRowSwipe = onRowSwipe
        let startExpanded = ProcessInfo.processInfo.arguments.contains("-uiTestReset")
        _isExpanded = AppStorage(wrappedValue: startExpanded, "mealSlotExpanded.\(mealType.rawValue)")
    }

    private var totalCalories: Double {
        NutritionCalculator.totalCalories(from: entries)
    }

    private var mealMacros: [(Macro, Int)] {
        [
            (.protein, Int(NutritionCalculator.totalProtein(from: entries).rounded())),
            (.carbs, Int(NutritionCalculator.totalCarbs(from: entries).rounded())),
            (.fat, Int(NutritionCalculator.totalFat(from: entries).rounded()))
        ]
    }

    private var showsRows: Bool { isExpanded && !entries.isEmpty }

    private var progress: Double {
        guard let mealTarget, mealTarget > 0 else { return 0 }
        return totalCalories / mealTarget
    }

    /// Newest first, so a freshly logged food pops in at the front of the stack.
    private var stackEntries: [LogEntry] {
        Array(entries.sorted { $0.createdAt > $1.createdAt }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if showsRows {
                HStack(spacing: AppSpacing.sm) {
                    ForEach(mealMacros, id: \.0) { macro, grams in
                        HStack(spacing: AppSpacing.xxs) {
                            Circle()
                                .fill(macro.pair.bg)
                                .frame(width: 6, height: 6)
                            Text("\(macro.shortLabel) \(grams) g")
                                .font(.appNumericSm)
                                .foregroundStyle(Color.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 11)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "Protein \(mealMacros[0].1) Gramm, Kohlenhydrate \(mealMacros[1].1) Gramm, Fett \(mealMacros[2].1) Gramm"
                )
                .transition(.opacity)
            }

            if entries.isEmpty, let hint = yesterdayHint, let onCopyYesterday {
                Rectangle()
                    .fill(Color.themeBorder)
                    .frame(height: 0.5)
                    .padding(.leading, 14)
                Button(action: onCopyYesterday) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.seaGlass)
                        Text(hint)
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        Text("Übernehmen")
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(Color.seaGlass)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mealSlot.\(mealType.rawValue).copyYesterday")
            }

            if showsRows {
                Rectangle()
                    .fill(Color.themeBorder)
                    .frame(height: 0.5)
                    .padding(.leading, 14)

                ForEach(entries) { entry in
                    // Swipe right → Nochmal, swipe left → Löschen (undo toast, so no
                    // confirmation). SwipeableRow reports its drags so HomeView's
                    // day swipe ignores them.
                    SwipeableRow(
                        id: entry.id,
                        openRowID: openRowID,
                        leading: RowSwipeAction(
                            label: "Nochmal", systemImage: "plus.square.on.square",
                            tint: Color.seaGlass, identifier: "entry.swipe.duplicate"
                        ) { onDuplicate(entry) },
                        trailing: RowSwipeAction(
                            label: "Löschen", systemImage: "trash",
                            tint: Color.warningRed, identifier: "entry.swipe.delete"
                        ) { onDelete(entry) },
                        onSwipeBegan: onRowSwipe
                    ) {
                        // onTapGesture + contextMenu on a plain view, NOT a Button:
                        // Button-primary-action + .contextMenu in a ScrollView drops
                        // taps (the long-press recognizer claims the touch first) —
                        // the source of the "entries don't react" reports.
                        LogEntryRow(entry: entry, useKJ: useKJ, mealContext: mealType)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // A tap on a swiped-open row only closes it.
                            if openRowID.wrappedValue == entry.id {
                                openRowID.wrappedValue = nil
                            } else {
                                onEdit(entry)
                            }
                        }
                        // ONE accessibility element per row. Without .combine the row
                        // fragments into per-text AX buttons whose activation points
                        // land outside the tappable area — VoiceOver and UI tests then
                        // "tap" the row without ever reaching onTapGesture.
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("entry.\(mealType.rawValue).\(entry.foodName)")
                        .accessibilityAction(named: "Nochmal loggen") { onDuplicate(entry) }
                        .accessibilityAction(named: "Löschen") { onDelete(entry) }
                        // Long-press → the full menu, including moving to another slot.
                        // Löschen routes through onDelete → the undo-toast flow, so no
                        // extra confirmation dialog is needed.
                        .contextMenu {
                            Button {
                                onEdit(entry)
                            } label: {
                                Label("Bearbeiten", systemImage: "pencil")
                            }
                            Button {
                                onDuplicate(entry)
                            } label: {
                                Label("Nochmal loggen", systemImage: "plus.square.on.square")
                            }
                            Button {
                                emojiTarget = EmojiPickTarget(name: entry.foodName)
                            } label: {
                                Label("Emoji ändern", systemImage: "face.smiling")
                            }
                            Menu {
                                ForEach(MealType.allCases, id: \.self) { meal in
                                    if meal != entry.mealType {
                                        Button(meal.rawValue) { onMove(entry, meal) }
                                    }
                                }
                            } label: {
                                Label("Verschieben zu…", systemImage: "arrow.left.arrow.right")
                            }
                            Button(role: .destructive) {
                                onDelete(entry)
                            } label: {
                                Label("Löschen", systemImage: "trash")
                            }
                        }
                    }
                }

                if let onSaveAsMeal {
                    Button(action: onSaveAsMeal) {
                        HStack(spacing: 6) {
                            Image(systemName: "bookmark")
                                .font(.system(size: 12, weight: .bold))
                            Text("Als Mahlzeit speichern")
                                .font(.appCaption.weight(.semibold))
                            Spacer()
                        }
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(mealType.rawValue) als Mahlzeit speichern")
                }
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: isExpanded)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: entries.count)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                .fill(Color.bgSecondary.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.22), lineWidth: 0.5)
                )
        )
        // Swiped rows reveal square action panes; keep them inside the card corners.
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.hero, style: .continuous))
        .sheet(item: $emojiTarget) { FoodEmojiPickerSheet(foodName: $0.name) }
        // NOTE: deliberately NO .accessibilityElement(children: .contain) here.
        // The container looked harmless but rerouted synthesized taps away from
        // the row buttons (row taps + long-presses dead under XCUITest). Tests
        // scope via the per-row ids ("entry.<slot>.<food>") instead.
    }

    // MARK: - Header

    /// Collapsed summary: icon stack, name, progress toward the slot target,
    /// total and the add button. Tapping it opens or closes the entry list.
    private var header: some View {
        HStack(spacing: 12) {
            Button {
                guard !entries.isEmpty else { onAdd(); return }
                isExpanded.toggle()
            } label: {
                HStack(spacing: 12) {
                    iconStack

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(mealType.rawValue)
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(1)
                            if !entries.isEmpty {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.textTertiary)
                                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            }
                        }
                        if mealTarget != nil {
                            MealProgressBar(progress: progress, tint: mealType.pair.bg)
                        }
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 1) {
                        Text(NutritionCalculator.formatCalories(totalCalories, useKJ: useKJ))
                            .font(.appNumericSm)
                            .foregroundStyle(entries.isEmpty ? Color.textTertiary : Color.textPrimary)
                            .contentTransition(.numericText(value: totalCalories))
                        if let mealTarget, mealTarget > 0 {
                            Text("von \(NutritionCalculator.displayEnergy(mealTarget, useKJ: useKJ).formatted())")
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(headerAccessibilityLabel)
            .accessibilityHint(entries.isEmpty ? "Essen hinzufügen" : (isExpanded ? "Einträge ausblenden" : "Einträge anzeigen"))
            .accessibilityIdentifier("mealSlot.\(mealType.rawValue).toggle")

            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.seaGlass)
                    .clipShape(Circle())
                    .minimumTapArea(visualSize: 32)
            }
            .buttonStyle(PremiumPressStyle())
            .accessibilityLabel("\(mealType.rawValue) hinzufügen")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var headerAccessibilityLabel: String {
        let displayed = NutritionCalculator.displayEnergy(totalCalories, useKJ: useKJ)
        let spoken = NutritionCalculator.spokenEnergyUnit(useKJ: useKJ)
        var parts = [mealType.rawValue]
        if let mealTarget, mealTarget > 0 {
            let targetDisplayed = NutritionCalculator.displayEnergy(mealTarget, useKJ: useKJ)
            parts.append("\(displayed) von \(targetDisplayed) \(spoken)")
        } else if !entries.isEmpty {
            parts.append("\(displayed) \(spoken)")
        }
        parts.append(entries.isEmpty ? "leer" : "\(entries.count) Eintr\(entries.count == 1 ? "ag" : "äge")")
        return parts.joined(separator: ", ")
    }

    /// Up to three overlapping food tiles (newest in front) plus a "+N" chip,
    /// or a dashed placeholder when the slot is empty.
    private var iconStack: some View {
        let tile: CGFloat = 34
        return HStack(spacing: -10) {
            if entries.isEmpty {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.textTertiary)
                    .frame(width: tile, height: tile)
                    .background(
                        RoundedRectangle(cornerRadius: tile * 0.3, style: .continuous)
                            .strokeBorder(Color.themeBorder, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                    )
            } else {
                ForEach(Array(stackEntries.enumerated()), id: \.element.id) { index, entry in
                    FoodThumbnail(foodName: entry.foodName, mealContext: mealType, size: tile)
                        .clipShape(Circle())
                        .background(Circle().fill(Color.bgSecondary))
                        .overlay(Circle().strokeBorder(Color.bgSecondary, lineWidth: 2.5))
                        .zIndex(Double(3 - index))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
        }
        // "+N" rides on the stack as a badge so it costs no header width.
        .overlay(alignment: .bottomTrailing) {
            if entries.count > 3 {
                Text("+\(entries.count - 3)")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.textPrimary)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 20, minHeight: 18)
                    .background(Capsule().fill(Color.bgTertiary))
                    .overlay(Capsule().strokeBorder(Color.bgSecondary, lineWidth: 2))
                    .offset(x: 6, y: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Thin capsule bar toward a slot target. Goes amber past 110 % so an
/// over-full meal reads differently from a filling one.
struct MealProgressBar: View {
    let progress: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.themeBorder.opacity(0.5))
                Capsule()
                    .fill(progress > 1.1 ? Color.orange : tint)
                    .frame(width: max(progress > 0 ? 4 : 0, geo.size.width * min(progress, 1)))
            }
        }
        .frame(height: 4)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: progress)
    }
}

struct LogEntryRow: View {
    let entry: LogEntry
    let useKJ: Bool
    let mealContext: MealType

    var body: some View {
        HStack(spacing: 12) {
            FoodThumbnail(foodName: entry.foodName, mealContext: mealContext, size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.foodName)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Text(portionDescription(entry))
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
            }

            Spacer()

            Text(NutritionCalculator.formatCalories(entry.calories, useKJ: useKJ))
                .font(.appNumericSm)
                .foregroundStyle(Color.textSecondary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// "2 Stück" / "73 g" / "1,5 Portion" — no pluralization (colloquial German).
    private func portionDescription(_ entry: LogEntry) -> String {
        let qty = entry.servings
        let qtyStr = qty == floor(qty) ? String(Int(qty)) : String(format: "%g", qty)
        return "\(qtyStr) \(entry.servingLabel ?? "Portion")"
    }
}
