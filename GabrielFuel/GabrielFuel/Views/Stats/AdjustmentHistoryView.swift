import SwiftUI
import SwiftData

/// Shows the last 12 weekly check-ins inline. "Show all" navigates to the full history.
struct AdjustmentHistoryView: View {
    @Query(sort: \WeeklyCheckin.date, order: .reverse) private var checkins: [WeeklyCheckin]
    @State private var showAll = false

    private var visible: [WeeklyCheckin] {
        Array(checkins.prefix(12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Anpassungsverlauf").font(.appHeadline).foregroundStyle(Color.textPrimary)
                Spacer()
                if checkins.count > 12 {
                    Button("Alle anzeigen") { showAll = true }
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                }
            }

            if checkins.isEmpty {
                Text("Noch keine Check-ins.")
                    .foregroundStyle(Color.textSecondary)
                    .font(.appBody)
            } else {
                ForEach(visible) { c in
                    AdjustmentRow(checkin: c)
                }
            }
        }
        .sheet(isPresented: $showAll) {
            AllAdjustmentsView()
        }
    }
}

private struct AdjustmentRow: View {
    let checkin: WeeklyCheckin

    // Audit fix I-5: cache the date formatter so the inline list doesn't rebuild
    // one per row on every render.
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yy"
        return f
    }()

    private var dateString: String {
        Self.dateFormatter.string(from: checkin.date)
    }

    var body: some View {
        HStack {
            Text(dateString).font(.appCaption).monospacedDigit().foregroundStyle(Color.textPrimary)
            Spacer()
            switch checkin.status {
            case .applied, .edited:
                if let applied = checkin.appliedTarget {
                    Text("\(Int(checkin.oldTarget).formatted()) → \(Int(applied).formatted())")
                        .font(.appCaption)
                        .monospacedDigit()
                        .foregroundStyle(Color.textPrimary)
                }
            case .skipped:
                Text("Übersprungen").font(.appCaption).foregroundStyle(Color.textSecondary)
            case .ignored:
                Text("Ignoriert").font(.appCaption).foregroundStyle(Color.textSecondary)
            case .insufficientData:
                Text("Daten unzulänglich").font(.appCaption).foregroundStyle(Color.textSecondary)
            }
            Spacer()
            statusBadge
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch checkin.status {
        case .applied:
            Text("✓").foregroundStyle(Color.seaGlass)
        case .edited:
            Text("✎").foregroundStyle(Color.seaGlass.opacity(0.7))
        case .skipped:
            Text("⊘").foregroundStyle(Color.textSecondary)
        case .ignored:
            Text("·").foregroundStyle(Color.textTertiary)
        case .insufficientData:
            Text("⚠").foregroundStyle(Color.warningRed)
        }
    }
}
