import SwiftUI
import SwiftData

/// Full-history view of every WeeklyCheckin ever recorded. Reached via "Show all"
/// from AdjustmentHistoryView and from the "Anpassungsverlauf" link in CalorieGoalDetailSheet.
struct AllAdjustmentsView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    var body: some View {
        NavigationStack {
            List {
                if checkins.isEmpty {
                    Text("Noch keine Check-ins.").foregroundStyle(.secondary)
                } else {
                    ForEach(checkins) { c in
                        DisclosureGroup {
                            DetailRows(checkin: c)
                        } label: {
                            CheckinSummaryRow(checkin: c)
                        }
                    }
                }
            }
            .navigationTitle("Anpassungsverlauf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}

private struct CheckinSummaryRow: View {
    let checkin: WeeklyCheckin
    private var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yyyy"
        return f.string(from: checkin.date)
    }

    var body: some View {
        HStack {
            Text(dateString).font(.subheadline).monospacedDigit()
            Spacer()
            statusText
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch checkin.status {
        case .applied:
            if let applied = checkin.appliedTarget {
                Text("\(Int(checkin.oldTarget)) → \(Int(applied)) ✓")
                    .foregroundStyle(.green)
                    .monospacedDigit()
            }
        case .edited:
            if let applied = checkin.appliedTarget {
                Text("\(Int(checkin.oldTarget)) → \(Int(applied)) ✎")
                    .foregroundStyle(.orange)
                    .monospacedDigit()
            }
        case .skipped: Text("Übersprungen").foregroundStyle(.secondary)
        case .ignored: Text("Ignoriert").foregroundStyle(.secondary)
        case .insufficientData: Text("Unzulänglich").foregroundStyle(.yellow)
        }
    }
}

private struct DetailRows: View {
    let checkin: WeeklyCheckin

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("Grund", reasonText(checkin.reasonCode))
            if let trend = checkin.trendWeight {
                row("Trend-Gewicht", String(format: "%.2f kg", trend))
            }
            if let change = checkin.trendChange14d {
                row("Trend-Δ 14T", String(format: "%+.2f kg", change))
            }
            if let avg = checkin.avgCaloriesLogged14d {
                row("Ø geloggt 14T", "\(Int(avg)) kcal")
            }
            if let tdee = checkin.tdeeEstimate {
                row("TDEE-Schätzung", "\(Int(tdee)) kcal")
            }
            row("Wiegungen 7T", "\(checkin.weighingsCount7d)")
            row("Log-Tage 7T", "\(checkin.logDaysCount7d)")
        }
        .padding(.leading)
        .font(.caption)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func reasonText(_ code: ReasonCode) -> String {
        switch code {
        case .trendOnTrack: return "Im Plan"
        case .trendLag: return "Trend zu langsam"
        case .trendOverpace: return "Trend zu schnell"
        case .trendOpposed: return "Trend gegenläufig"
        case .plateau: return "Plateau"
        case .insufficientWeighings: return "Zu wenig Wiegungen"
        case .insufficientLogDays: return "Zu wenig Log-Tage"
        case .highVariance: return "Hohe Schwankung"
        case .userSkipped: return "Übersprungen"
        case .userEdited: return "Manuell angepasst"
        }
    }
}
