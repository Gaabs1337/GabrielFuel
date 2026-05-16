import SwiftUI

/// Three-mode segmented pill row that lets StatsView swap which chart is rendered
/// (calories / macros / weight) without growing the page into a long scroll.
/// Modelled after the TimeRangePicker visually but uses a custom capsule so we can
/// brand-tint the active segment with `seaGlass` instead of the system accent.
enum StatsChartMode: String, CaseIterable, Identifiable {
    case calories, macros, weight
    var id: Self { self }

    var label: String {
        switch self {
        case .calories: return "Kalorien"
        case .macros:   return "Makros"
        case .weight:   return "Gewicht"
        }
    }

    var icon: String {
        switch self {
        case .calories: return "flame.fill"
        case .macros:   return "chart.bar.fill"
        case .weight:   return "scalemass.fill"
        }
    }
}

struct ChartSelector: View {
    @Binding var selected: StatsChartMode

    var body: some View {
        HStack(spacing: 0) {
            ForEach(StatsChartMode.allCases) { mode in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selected = mode
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 12, weight: .heavy))
                        Text(mode.label)
                            .font(.appPill)
                            .tracking(0.4)
                    }
                    .foregroundStyle(selected == mode ? Color.seaGlass : Color.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        selected == mode
                            ? Color.seaGlass.opacity(0.10)
                            : Color.clear
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.label)
                .accessibilityAddTraits(selected == mode ? .isSelected : [])
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(Color.bgSecondary)
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
        )
    }
}
