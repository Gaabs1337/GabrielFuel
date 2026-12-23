import SwiftUI
import SwiftData

/// Full-history view of every WeeklyCheckin ever recorded. Reached via "Show all"
/// from AdjustmentHistoryView and from the "Anpassungsverlauf" link in CalorieGoalDetailSheet.
struct AllAdjustmentsView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if checkins.isEmpty {
                        Text("Noch keine Check-ins.")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .premiumCard()
                    } else {
                        ForEach(checkins) { c in
                            CheckinCard(checkin: c)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .background(Color.bgPrimary)
            .navigationTitle("Anpassungsverlauf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                        .foregroundStyle(Color.seaGlass)
                }
            }
        }
    }
}

private struct CheckinCard: View {
    let checkin: WeeklyCheckin
    @State private var expanded = false

    // Audit fix I-5: cache the date formatter so the list doesn't rebuild one
    // per row on every render.
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yyyy"
        return f
    }()

    private var dateString: String {
        Self.dateFormatter.string(from: checkin.date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack {
                    Text(dateString)
                        .font(.appHeadline)
                        .monospacedDigit()
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    statusText
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .buttonStyle(.plain)

            if expanded {
                DetailRows(checkin: checkin)
                    .padding(.top, 4)
            }
        }
        .padding()
        .premiumCard()
    }

    @ViewBuilder
    private var statusText: some View {
        switch checkin.status {
        case .applied:
            if let applied = checkin.appliedTarget {
                HStack(spacing: 4) {
                    Text("\(Int(checkin.oldTarget).formatted()) → \(Int(applied).formatted())")
                        .font(.appBody)
                        .monospacedDigit()
                        .foregroundStyle(Color.textPrimary)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.seaGlassDim)
                .clipShape(Capsule())
            }
        case .edited:
            if let applied = checkin.appliedTarget {
                Text("\(Int(checkin.oldTarget).formatted()) → \(Int(applied).formatted()) ✎")
                    .font(.appBody)
                    .foregroundStyle(Color.seaGlass.opacity(0.85))
                    .monospacedDigit()
            }
        case .skipped:
            Text("Übersprungen").font(.appBody).foregroundStyle(Color.textSecondary)
        case .ignored:
            Text("Ignoriert").font(.appBody).foregroundStyle(Color.textSecondary)
        case .insufficientData:
            Text("Unzulänglich").font(.appBody).foregroundStyle(Color.warningRed)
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
                row("Ø geloggt 14T", "\(Int(avg.rounded())) kcal")
            }
            if let tdee = checkin.tdeeEstimate {
                row("TDEE-Schätzung", "\(Int(tdee.rounded())) kcal")
            }
            row("Wiegungen 7T", "\(checkin.weighingsCount7d)")
            row("Log-Tage 7T", "\(checkin.logDaysCount7d)")
        }
        .font(.appCaption)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Color.textSecondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(Color.textPrimary)
        }
    }

    private func reasonText(_ code: ReasonCode) -> String {
        switch code {
        case .trendOnTrack: return "Im Plan"
        case .trendLag: return "Trend zu langsam"
        case .trendOverpace: return "Trend zu schnell"
        case .trendOpposed: return "Trend gegenläufig"
        case .plateau: return "Plateau"
        case .insufficientHistory: return "Trend noch zu kurz"
        case .insufficientWeighings: return "Zu wenig Wiegungen"
        case .insufficientLogDays: return "Zu wenig Log-Tage"
        case .highVariance: return "Hohe Schwankung"
        case .userSkipped: return "Übersprungen"
        case .userEdited: return "Manuell angepasst"
        case .adherenceGap: return "Abweichung vom Ziel"
        }
    }
}
