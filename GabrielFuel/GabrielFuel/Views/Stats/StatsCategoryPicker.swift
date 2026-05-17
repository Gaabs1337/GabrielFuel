import SwiftUI

/// Five analytical "lanes" the Stats tab is split into. Replaces the single long
/// scroll of cards with a focused per-category surface so users can drill into
/// what they care about. `.adaptive` is hidden when adaptive mode is off; the
/// other four are always visible.
enum StatsCategory: String, CaseIterable, Identifiable {
    case kalorien     = "Kalorien"
    case makros       = "Makros"
    case gewicht      = "Gewicht"
    case lebensmittel = "Lebensmittel"
    case adaptive     = "Adaptive"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .kalorien:     return "flame.fill"
        case .makros:       return "fork.knife"
        case .gewicht:      return "scalemass.fill"
        case .lebensmittel: return "leaf.fill"
        case .adaptive:     return "sparkles"
        }
    }
}

/// Horizontally-scrolling chip selector. Five categories don't fit a segmented
/// control on iPhone width once "Lebensmittel" enters the picture — chips give
/// us readable labels and a free icon per category.
struct StatsCategoryPicker: View {
    @Binding var selected: StatsCategory
    let adaptiveModeEnabled: Bool

    private var visible: [StatsCategory] {
        adaptiveModeEnabled
            ? StatsCategory.allCases
            : StatsCategory.allCases.filter { $0 != .adaptive }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(visible) { cat in
                    chip(cat)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func chip(_ cat: StatsCategory) -> some View {
        let isSelected = cat == selected
        return Button {
            withAnimation(.easeOut(duration: 0.18)) {
                selected = cat
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: cat.icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(cat.rawValue)
                    .font(.appBody.weight(isSelected ? .bold : .regular))
            }
            .foregroundStyle(isSelected ? Color.bgPrimary : Color.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(isSelected ? Color.seaGlass : Color.bgTertiary)
            )
        }
        .buttonStyle(.plain)
    }
}
