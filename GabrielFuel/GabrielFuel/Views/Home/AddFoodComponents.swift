import SwiftUI
import SwiftData

/// Compact icon rail for the three add modes. Switches to a horizontal scroll
/// for accessibility Dynamic Type instead of crushing labels.
struct AddFoodModeBar: View {
    @Binding var selection: AddFoodTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func button(for tab: AddFoodTab, flexible: Bool) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(tab.rawValue)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(selection == tab ? Color.seaGlass : Color.textSecondary)
            .frame(maxWidth: flexible ? .infinity : nil, minHeight: 48)
            .frame(minWidth: flexible ? nil : 72)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.compact, style: .continuous)
                    .fill(selection == tab ? Color.seaGlass.opacity(0.13) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PremiumPressStyle())
        .accessibilityLabel(tab.accessibilityLabel)
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
        .accessibilityIdentifier("addfood.mode.\(tab.rawValue)")
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(AddFoodTab.allCases, id: \.self) { button(for: $0, flexible: false) }
                }
            }
        } else {
            HStack(spacing: 4) {
                ForEach(AddFoodTab.allCases, id: \.self) { button(for: $0, flexible: true) }
            }
        }
    }
}

struct UndoAddToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.seaGlass)
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            Spacer()
            Button("Rückgängig", action: onUndo)
                .font(.appBody.weight(.semibold))
                .foregroundStyle(Color.seaGlass)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

/// Brief confirmation banner after a scanned product was logged — keeps the
/// multi-scan loop tight: scan → portion → toast → next scan.
struct ScanSuccessToast: View {
    let name: String
    let kcal: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.seaGlass)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text("\(kcal) kcal hinzugefügt")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
}

/// Maps a broad food category to one restrained SF Symbol. Generic category
/// symbols avoid misleading specifics (the former strawberry represented every fruit).
enum FoodIcon {
    static func symbol(category: String?) -> String {
        switch category {
        case "fruit":     return "leaf.fill"
        case "vegetable": return "carrot.fill"
        case "grain":     return "circle.grid.cross.fill"
        case "dairy":     return "drop.fill"
        case "fish":      return "fish.fill"
        case "egg":       return "oval.portrait.fill"
        case "nuts":      return "leaf.circle.fill"
        case "drink":     return "cup.and.saucer.fill"
        default:          return "fork.knife"
        }
    }
}
