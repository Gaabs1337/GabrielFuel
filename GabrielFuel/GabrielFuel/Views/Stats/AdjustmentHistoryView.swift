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
                Text("Anpassungsverlauf").font(.headline)
                Spacer()
                if checkins.count > 12 {
                    Button("Alle anzeigen") { showAll = true }
                        .font(.caption)
                }
            }

            if checkins.isEmpty {
                Text("Noch keine Check-ins.")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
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
    private var dateString: String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yy"
        return f.string(from: checkin.date)
    }

    var body: some View {
        HStack {
            Text(dateString).font(.caption).monospacedDigit()
            Spacer()
            switch checkin.status {
            case .applied, .edited:
                if let applied = checkin.appliedTarget {
                    Text("\(Int(checkin.oldTarget)) → \(Int(applied))")
                        .font(.caption)
                        .monospacedDigit()
                }
            case .skipped:
                Text("Übersprungen").font(.caption).foregroundStyle(.secondary)
            case .ignored:
                Text("Ignoriert").font(.caption).foregroundStyle(.secondary)
            case .insufficientData:
                Text("Daten unzulänglich").font(.caption).foregroundStyle(.secondary)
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
            Text("✓").foregroundStyle(.green)
        case .edited:
            Text("✎").foregroundStyle(.orange)
        case .skipped:
            Text("⊘").foregroundStyle(.secondary)
        case .ignored:
            Text("·").foregroundStyle(.tertiary)
        case .insufficientData:
            Text("⚠").foregroundStyle(.yellow)
        }
    }
}
