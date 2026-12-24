import SwiftUI
import SwiftData

/// Completion is a transition, not a dead end. The reached target is either
/// retired into maintenance or replaced by a validated new destination.
struct TargetReachedCard: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: UserSettings
    @Query private var weighings: [WeightEntry]
    @State private var showNewGoal = false
    @State private var saveError = false

    private var currentWeight: Double? {
        weighings.max(by: { $0.date < $1.date })?.weight
            ?? TrendWeightCalculator.computeTrend(weighings: weighings).last?.trend
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.seaGlass.opacity(0.13))
                        .frame(width: 38, height: 38)
                    Image(systemName: "checkmark")
                        .font(.appHeadline)
                        .foregroundStyle(Color.seaGlass)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("ZIEL ERREICHT")
                        .font(.appPill)
                        .tracking(1.4)
                        .foregroundStyle(Color.seaGlass)
                    if let target = settings.targetWeightKg {
                        Text(String(german: "%.1f kg", target))
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                    }
                }
            }

            Text("Dein bisheriges Ziel ist abgeschlossen. Wähle bewusst, wie GabrielFuel dich als Nächstes begleiten soll.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button("Gewicht halten") {
                if !apply(AdaptiveAlgorithmService.maintenancePlan()) { saveError = true }
            }
            .primaryCTAStyle()
            .accessibilityIdentifier("goalReached.maintain")

            if currentWeight != nil {
                Button {
                    showNewGoal = true
                } label: {
                    HStack {
                        Text("Neues Ziel setzen")
                            .font(.appBody)
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(.appCaption)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.bgTertiary)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goalReached.newGoal")
            }
        }
        .padding(18)
        .premiumCard()
        .sheet(isPresented: $showNewGoal) {
            if let currentWeight {
                NewGoalAfterReachedSheet(
                    settings: settings,
                    currentWeightKg: currentWeight,
                    onApply: apply
                )
            }
        }
        .alert("Ziel konnte nicht gespeichert werden", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Bitte versuche es erneut.")
        }
    }

    private func apply(_ plan: GoalTransitionPlan) -> Bool {
        settings.goalMode = plan.mode
        settings.weeklyRateKg = plan.weeklyRateKg
        settings.targetWeightKg = plan.targetWeightKg
        settings.adaptiveModeEnabled = true
        // Immediately align the daily calorie target with the new goal rate instead of
        // keeping the user stuck in their previous deficit/surplus for weeks.
        var checkinDescriptor = FetchDescriptor<WeeklyCheckin>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        checkinDescriptor.fetchLimit = 20
        let recentCheckins = (try? modelContext.fetch(checkinDescriptor)) ?? []
        if let latestTDEE = recentCheckins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate
            ?? settings.initialTDEE {
            settings.dailyCalorieGoal = AdaptiveAlgorithmService.initialTarget(
                tdee: latestTDEE,
                goalRateKgPerWeek: plan.weeklyRateKg
            )
            settings.tdeeLastRecalibratedAt = Date()
        }
        do {
            try modelContext.save()
            WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings)
            return true
        } catch {
            modelContext.rollback()
            return false
        }
    }
}

private struct NewGoalAfterReachedSheet: View {
    private enum Direction: String, CaseIterable, Hashable {
        case cut
        case bulk

        var title: String { self == .cut ? "Abnehmen" : "Aufbauen" }
    }

    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    let currentWeightKg: Double
    let onApply: (GoalTransitionPlan) -> Bool

    @State private var direction: Direction
    @State private var targetWeightKg: Double
    @State private var rateMagnitude: Double
    @State private var saveError = false

    init(
        settings: UserSettings,
        currentWeightKg: Double,
        onApply: @escaping (GoalTransitionPlan) -> Bool
    ) {
        self.settings = settings
        self.currentWeightKg = currentWeightKg
        self.onApply = onApply
        let initialDirection: Direction = settings.goalMode == .bulk ? .bulk : .cut
        _direction = State(initialValue: initialDirection)
        _targetWeightKg = State(initialValue: initialDirection == .cut
            ? max(30, currentWeightKg - 5)
            : currentWeightKg + 5)
        _rateMagnitude = State(initialValue: initialDirection == .cut ? 0.5 : 0.25)
    }

    private var plan: GoalTransitionPlan? {
        AdaptiveAlgorithmService.newGoalPlan(
            currentWeightKg: currentWeightKg,
            targetWeightKg: targetWeightKg,
            rateMagnitudeKgPerWeek: rateMagnitude,
            intendedMode: direction == .cut ? .cut : .bulk
        )
    }

    private var rateRange: ClosedRange<Double> {
        direction == .cut ? 0.10...1.0 : 0.05...0.5
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Neues Ziel")
                            .font(.appHero)
                            .foregroundStyle(Color.textPrimary)
                        Text("Aktuell \(currentWeightKg, specifier: "%.1f") kg")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                    }

                    Picker("Richtung", selection: $direction) {
                        ForEach(Direction.allCases, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: direction) { _, newDirection in
                        targetWeightKg = newDirection == .cut
                            ? max(30, currentWeightKg - 5)
                            : currentWeightKg + 5
                        rateMagnitude = newDirection == .cut ? 0.5 : 0.25
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Zielgewicht")
                            .font(.appHeadline)
                            .foregroundStyle(Color.textPrimary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            TextField("Zielgewicht", value: $targetWeightKg, format: .number.precision(.fractionLength(1)))
                                .keyboardType(.decimalPad)
                                .font(.appNumericLg)
                                .foregroundStyle(Color.textPrimary)
                                .accessibilityIdentifier("newGoal.targetWeight")
                            Text("kg")
                                .font(.appBody)
                                .foregroundStyle(Color.textSecondary)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.bgTertiary)
                        )
                        if plan == nil {
                            Text(direction == .cut
                                 ? "Wähle 30–300 kg und mindestens 0,2 kg unter deinem aktuellen Gewicht."
                                 : "Wähle 30–300 kg und mindestens 0,2 kg über deinem aktuellen Gewicht.")
                                .font(.appCaption)
                                .foregroundStyle(Color.warningRed)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Tempo")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text("\(rateMagnitude, specifier: "%.2f") kg/Woche")
                                .font(.appNumericSm)
                                .foregroundStyle(Color.seaGlass)
                        }
                        Slider(value: $rateMagnitude, in: rateRange, step: 0.05)
                            .tint(Color.seaGlass)
                        Text("GabrielFuel passt weiterhin nur schrittweise an und begrenzt automatische Änderungen auf \(Energy.text(150)) pro Check-in.")
                            .font(.appCaption)
                            .foregroundStyle(Color.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button("Ziel übernehmen") {
                        guard let plan else { return }
                        if onApply(plan) {
                            dismiss()
                        } else {
                            saveError = true
                        }
                    }
                    .primaryCTAStyle()
                    .disabled(plan == nil)
                    .opacity(plan == nil ? 0.45 : 1)
                    .accessibilityIdentifier("newGoal.apply")
                }
                .padding(20)
            }
            .background(Color.bgPrimary)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Abbrechen") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
        .presentationDetents([.large])
        .alert("Ziel konnte nicht gespeichert werden", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Bitte versuche es erneut.")
        }
    }
}
