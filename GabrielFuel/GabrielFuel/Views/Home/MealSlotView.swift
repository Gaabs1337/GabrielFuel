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

    var body: some View {
        let pair = mealType.pair
        VStack(alignment: .leading, spacing: 0) {
            // Header row
            HStack(spacing: 10) {
                MealPill(meal: mealType, compact: true)

                if !entries.isEmpty {
                    // The pill and the kcal total never wrap, so this is the header
                    // row's only flexible element. Fall back to a compact "2×" when
                    // the long slot names (MITTAGESSEN/ABENDESSEN) leave no room —
                    // a truncated "2 Eintr…" reads worse than the short form.
                    ViewThatFits(in: .horizontal) {
                        Text("\(entries.count) Eintr\(entries.count == 1 ? "ag" : "äge")")
                        Text("\(entries.count)×")
                    }
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .layoutPriority(-1)
                }

                Spacer()

                if !entries.isEmpty {
                    Text(NutritionCalculator.formatCalories(totalCalories, useKJ: useKJ))
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary.opacity(0.75))
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.25), value: totalCalories)
                        // Keep "422 kcal" on one line — with the pill fixed-size the
                        // squeeze moved here and wrapped it into "422\nkcal".
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if !entries.isEmpty, let onSaveAsMeal {
                    Button(action: onSaveAsMeal) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 30, height: 30)
                            .background(Color.bgPrimary.opacity(0.72))
                            .clipShape(Circle())
                            .minimumTapArea(visualSize: 30)
                    }
                    .buttonStyle(PremiumPressStyle())
                    .accessibilityLabel("\(mealType.rawValue) als Mahlzeit speichern")
                }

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
            .padding(.vertical, 13)

            if !entries.isEmpty {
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

            if !entries.isEmpty {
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
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(Color.bgSecondary.opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .strokeBorder(Color.themeBorder.opacity(0.22), lineWidth: 0.5)
                )
                .overlay(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(pair.bg.opacity(0.72))
                        .frame(width: 3)
                        .padding(.vertical, 14)
                }
        )
        // Swiped rows reveal square action panes; keep them inside the card corners.
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        // NOTE: deliberately NO .accessibilityElement(children: .contain) here.
        // The container looked harmless but rerouted synthesized taps away from
        // the row buttons (row taps + long-presses dead under XCUITest). Tests
        // scope via the per-row ids ("entry.<slot>.<food>") instead.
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
