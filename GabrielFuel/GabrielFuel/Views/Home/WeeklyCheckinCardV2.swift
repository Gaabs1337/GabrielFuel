import SwiftUI
import SwiftData

/// Hero moment-of-truth card for the weekly adaptive-algorithm check-in.
///
/// V2 visual layer: screen-spanning chrome with 20pt radius / 20pt padding,
/// hero kcal stat with numeric content transition, seaGlass-tinted diff pill,
/// primary CTA in seaGlass + glow shadow, secondary actions as hairline-stroke
/// outlines. All SwiftData mutation, plateau/drift detection, reason-code copy
/// and EditTargetSheet wiring are preserved verbatim from V1.
struct WeeklyCheckinCardV2: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: UserSettings
    let suggestion: AdjustmentSuggestion
    @Query private var allWeighings: [WeightEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]
    @State private var showEditSheet = false

    private var plateauActive: Bool {
        // Interpolated like the check-in itself; nil = less than 28 days of trend.
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: allWeighings)
        let change = TrendWeightCalculator.trendChange(overDays: 28, in: trendPoints)
        return AdaptiveAlgorithmService.isPlateau(
            trendChange28d: change ?? 0,
            mode: settings.goalMode ?? .maintain,
            hasFullHistory: change != nil
        )
    }

    private var driftDetected: Bool {
        let prev = checkins.first(where: { $0.tdeeEstimate != nil })?.tdeeEstimate
        return AdaptiveAlgorithmService.tdeeDriftDetected(
            current: suggestion.dataSnapshot.tdeeEstimate ?? 0,
            previous: prev
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Wochen-Check-in")
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(Color.seaGlassOnTint)

            Text("Empfehlung der Woche")
                .font(.appHero)
                .foregroundStyle(Color.textPrimary)

            if let suggested = suggestion.suggestedTarget {
                let useKJ = settings.useKilojoules
                let unit = NutritionCalculator.energyUnit(useKJ: useKJ)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(NutritionCalculator.displayEnergy(suggested, useKJ: useKJ).formatted())")
                        .font(.appNumericLg)
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText())
                    Text("\(unit) / Tag")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                }

                if let diff = suggestion.kcalDiff, diff != 0 {
                    let displayDiff = NutritionCalculator.displayEnergy(diff, useKJ: useKJ)
                    Text(displayDiff >= 0 ? "+\(displayDiff) \(unit)" : "\(displayDiff) \(unit)")
                        .font(.appPill).tracking(0.4)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(
                            Capsule().fill(
                                (diff >= 0 ? Color.seaGlass : Color.warningRed).opacity(0.12)
                            )
                        )
                        .foregroundStyle(diff >= 0 ? Color.seaGlass : Color.warningRed)
                }

                if suggestion.multiWeekConvergence, let diff = suggestion.kcalDiff, abs(diff) >= 1 {
                    let absDisplay = NutritionCalculator.displayEnergy(abs(diff), useKJ: useKJ)
                    Text("Zum Schutz vor Ausreißern auf \(absDisplay) \(unit) begrenzt.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }

                Text(reasonText(for: suggestion.reasonCode))
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)

                if let change14d = suggestion.dataSnapshot.trendChange14d {
                    HStack(spacing: 18) {
                        rateMetric(label: "Trend", value: change14d / 2)
                        rateMetric(label: "Ziel", value: settings.weeklyRateKg ?? 0)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 2)
                }

                if let average = suggestion.dataSnapshot.avgCaloriesLogged14d,
                   let tdee = suggestion.dataSnapshot.tdeeEstimate {
                    let avgText = NutritionCalculator.formatGroupedCalories(average, useKJ: useKJ)
                    let tdeeText = NutritionCalculator.formatGroupedCalories(tdee, useKJ: useKJ)
                    Text("Basis: Ø \(avgText) an vollständigen Tagen · TDEE ≈ \(tdeeText)")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }

                if plateauActive {
                    Label("Plateau seit 4+ Wochen — Re-Feed oder TDEE-Recalibration erwägen.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.appCaption)
                        .foregroundStyle(Color.warningRed)
                }
                if driftDetected {
                    Label("TDEE-Schätzung verschoben — Anpassung konservativ.",
                          systemImage: "info.circle.fill")
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                }

                VStack(spacing: 10) {
                    Button(action: { apply(suggested) }) {
                        Text("Übernehmen")
                    }
                    .primaryCTAStyle()

                    HStack(spacing: 10) {
                        secondaryButton(label: "Bearbeiten") { showEditSheet = true }
                        secondaryButton(label: "Diese Woche skippen") { skip() }
                    }
                }
                .padding(.top, 4)
            } else {
                // Confidence gate failed — show reason inline
                Text(reasonText(for: suggestion.reasonCode))
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                )
        )
        .sheet(isPresented: $showEditSheet) {
            EditTargetSheet(suggested: suggestion.suggestedTarget ?? settings.dailyCalorieGoal) { newValue in
                applyEdited(newValue)
            }
        }
    }

    private func rateMetric(label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.appPill)
                .tracking(0.9)
                .foregroundStyle(Color.textTertiary)
            Text(String(format: "%+.2f kg/W", value))
                .font(.appNumericSm)
                .foregroundStyle(Color.textPrimary)
        }
    }

    private func secondaryButton(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.appCaption)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(Color.textSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.themeBorder, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
    }

    private func reasonText(for code: ReasonCode) -> String {
        switch code {
        case .trendOnTrack: return "Du bist im Plan. Keine Anpassung nötig."
        case .trendLag:
            if (suggestion.kcalDiff ?? 0) == 0 {
                return settings.goalMode == .bulk
                    ? "Zunahme etwas langsamer als geplant — aktuelles Ziel bleibt stabil."
                    : "Abnahme etwas langsamer als geplant — aktuelles Ziel bleibt stabil."
            }
            return settings.goalMode == .bulk
                ? "Zunahme langsamer als geplant — kleine Erhöhung empfohlen."
                : "Abnahme langsamer als geplant — kleine Reduktion empfohlen."
        case .trendOverpace:
            if (suggestion.kcalDiff ?? 0) == 0 {
                return settings.goalMode == .bulk
                    ? "Zunahme etwas schneller als geplant — aktuelles Ziel bleibt stabil."
                    : "Abnahme etwas schneller als geplant — aktuelles Ziel bleibt stabil."
            }
            return settings.goalMode == .bulk
                ? "Zunahme schneller als geplant — kleine Reduktion empfohlen."
                : "Abnahme schneller als geplant — etwas mehr Energie empfohlen."
        case .trendOpposed:
            return settings.goalMode == .maintain
                ? "Gewicht driftet aus dem Haltebereich — vorsichtige Korrektur empfohlen."
                : "Trend läuft aktuell gegen dein Ziel — vorsichtige Korrektur empfohlen."
        case .adherenceGap:
            let gap = abs(suggestion.dataSnapshot.adherenceGap7d ?? 0)
            let gapText = NutritionCalculator.formatCalories(gap, useKJ: settings.useKilojoules)
            let under = (suggestion.dataSnapshot.adherenceGap7d ?? 0) < 0
            let intake = "Du hast im Schnitt \(gapText) \(under ? "unter" : "über") deinem Ziel gegessen"
            // Only claim a causal effect when the observed trend actually deviates in the matching direction.
            let observed = (suggestion.dataSnapshot.trendChange14d ?? 0) / 2
            let goal = settings.weeklyRateKg ?? 0
            let delta = observed - goal
            let matchesDirection = (under && delta < -AdaptiveAlgorithmService.rateDeadbandKgPerWeek)
                || (!under && delta > AdaptiveAlgorithmService.rateDeadbandKgPerWeek)
            guard matchesDirection else {
                return "\(intake). Dein Ziel wird an deinen tatsächlichen Verbrauch angepasst."
            }
            let effect: String
            switch settings.goalMode ?? .maintain {
            case .cut: effect = under ? "deshalb nimmst du schneller ab als geplant" : "deshalb nimmst du langsamer ab als geplant"
            case .bulk: effect = under ? "deshalb nimmst du langsamer zu als geplant" : "deshalb nimmst du schneller zu als geplant"
            case .maintain: effect = under ? "deshalb sinkt dein Gewicht" : "deshalb steigt dein Gewicht"
            }
            return "\(intake) – \(effect). Das neue Ziel basiert auf deinem tatsächlichen Verbrauch."
        case .plateau: return "Plateau seit 4 Wochen. Erwäge Re-Feed-Woche oder TDEE-Recalibration."
        case .insufficientHistory:
            return "Für eine sichere Empfehlung fehlen noch 14 volle Tage Trendverlauf."
        case .insufficientWeighings:
            return "Bitte wiege dich häufiger — \(suggestion.dataSnapshot.weighingsCount7d) von 4 nötigen Messungen."
        case .insufficientLogDays:
            let snap = suggestion.dataSnapshot
            if snap.logDaysCount7d >= 5 {
                return "Logge an mehr vollständigen Tagen — aktuell \(snap.completeLogDays14d) von \(AdaptiveAlgorithmService.minimumCompleteDays14d) in den letzten 14 Tagen."
            }
            return "Logge an mehr Tagen — aktuell \(snap.logDaysCount7d) von 5 nötigen Tagen."
        case .highVariance:
            return "Hohe Schwankung in den Wiegungen — warte bis Trend stabilisiert (möglicher Wasser-Spike)."
        case .userSkipped: return "Diese Woche übersprungen."
        case .userEdited: return "Manuell angepasst."
        }
    }

    private func apply(_ value: Double) {
        settings.dailyCalorieGoal = value
        settings.tdeeLastRecalibratedAt = Date()
        record(.applied, applied: value)
    }

    private func applyEdited(_ value: Double) {
        settings.dailyCalorieGoal = value
        settings.tdeeLastRecalibratedAt = Date()
        record(.edited, applied: value)
    }

    private func skip() {
        record(.skipped, applied: nil)
    }

    private func record(_ status: CheckinStatus, applied: Double?) {
        let snap = suggestion.dataSnapshot
        // Anchor the check-in to the most recent Sunday so that HomeView.shouldShowCheckinCard
        // (which keys off the Sunday's startOfDay) hides the card immediately, regardless of
        // which weekday the user actually accepts on. Audit fix C-1.
        let checkin = WeeklyCheckin(
            date: DateHelper.mostRecentSundayStart(),
            status: status,
            oldTarget: suggestion.oldTarget,
            suggestedTarget: suggestion.suggestedTarget,
            appliedTarget: applied,
            reasonCode: status == .skipped ? .userSkipped : (status == .edited ? .userEdited : suggestion.reasonCode),
            trendWeight: snap.trendWeight,
            trendChange14d: snap.trendChange14d,
            avgCaloriesLogged14d: snap.avgCaloriesLogged14d,
            tdeeEstimate: snap.tdeeEstimate,
            weighingsCount7d: snap.weighingsCount7d,
            logDaysCount7d: snap.logDaysCount7d,
            trendStddev7d: snap.trendStddev7d
        )
        modelContext.insert(checkin)
        try? modelContext.save()
        WidgetSnapshotWriter.refreshToday(context: modelContext, settings: settings)
    }
}
