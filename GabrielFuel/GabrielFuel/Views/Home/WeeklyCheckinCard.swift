import SwiftUI
import SwiftData

/// Active card that surfaces the weekly check-in. Persists on Home until the user
/// taps Apply / Edit / Skip. Visible only on Sundays (or later if not yet acted on).
struct WeeklyCheckinCard: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: UserSettings
    let suggestion: AdjustmentSuggestion
    @Query private var allWeighings: [WeightEntry]
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]
    @State private var showEditSheet = false

    private var plateauActive: Bool {
        let trendPoints = TrendWeightCalculator.computeTrend(weighings: allWeighings)
        let cutoff28d = Calendar.current.date(byAdding: .day, value: -28, to: Date())!
        let trendNow = trendPoints.last?.trend ?? 0
        let trend28dAgo = trendPoints.last(where: { $0.date <= cutoff28d })?.trend
        let hasFullHistory = trend28dAgo != nil
        let change = (trendNow - (trend28dAgo ?? trendNow))
        return AdaptiveAlgorithmService.isPlateau(
            trendChange28d: change,
            mode: settings.goalMode ?? .maintain,
            hasFullHistory: hasFullHistory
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(.green)
                Text("Wöchentlicher Check-in").font(.headline)
            }

            if let suggested = suggestion.suggestedTarget {
                Text("Empfohlen: \(Int(suggested)) kcal")
                    .font(.title3.bold())
                if let diff = suggestion.kcalDiff {
                    Text(diff >= 0 ? "+\(Int(diff)) kcal" : "\(Int(diff)) kcal")
                        .foregroundStyle(diff >= 0 ? .green : .orange)
                }
                if suggestion.multiWeekConvergence, let diff = suggestion.kcalDiff {
                    Text("Vollständige Anpassung über ~\(Int((abs(diff) / 150).rounded(.up))) Wochen")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(reasonText(for: suggestion.reasonCode))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if plateauActive {
                    Label("Plateau seit 4+ Wochen — Re-Feed oder TDEE-Recalibration erwägen.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if driftDetected {
                    Label("TDEE-Schätzung hat sich deutlich verschoben — möglicher Logging-Wechsel. Anpassung konservativ.",
                          systemImage: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
                Divider()
                HStack(spacing: 12) {
                    Button("Übernehmen") { apply(suggested) }
                        .buttonStyle(.borderedProminent)
                    Button("Editieren") { showEditSheet = true }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Überspringen") { skip() }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                }
            } else {
                // Confidence gate failed
                Text(reasonText(for: suggestion.reasonCode))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showEditSheet) {
            EditTargetSheet(suggested: suggestion.suggestedTarget ?? settings.dailyCalorieGoal) { newValue in
                applyEdited(newValue)
            }
        }
    }

    private func reasonText(for code: ReasonCode) -> String {
        switch code {
        case .trendOnTrack: return "Du bist im Plan. Keine Anpassung nötig."
        case .trendLag: return "Trend langsamer als geplant — Empfehlung: Defizit erhöhen."
        case .trendOverpace: return "Trend schneller als geplant — Empfehlung: Defizit verringern."
        case .trendOpposed: return "Trend gegenläufig zum Ziel — Empfehlung beim nächsten Check-in."
        case .plateau: return "Plateau seit 4 Wochen. Erwäge Re-Feed-Woche oder TDEE-Recalibration."
        case .insufficientWeighings:
            return "Bitte wiege dich häufiger — \(suggestion.dataSnapshot.weighingsCount7d) von 4 nötigen Messungen."
        case .insufficientLogDays:
            return "Logge an mehr Tagen — aktuell \(suggestion.dataSnapshot.logDaysCount7d) von 5 nötigen Tagen."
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
        let checkin = WeeklyCheckin(
            date: Date(),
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
    }
}
