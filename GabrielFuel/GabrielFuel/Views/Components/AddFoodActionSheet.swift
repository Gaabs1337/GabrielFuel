import SwiftUI

/// Logical entry-point chosen from the action sheet that the centre "+" button
/// presents. Mapped to `AddFoodTab` by ContentView when actually presenting
/// `AddFoodSheet`.
enum AddFoodPath: Hashable {
    case search, barcode, quick, recipe
}

/// Bottom-sheet with four large action cards — one for each logging path.
/// Presented by the centre "+" of the `CustomTabBar`. On selection it writes
/// the choice into the binding and dismisses; the parent observes the change
/// and chains the real `AddFoodSheet` with the matching tab pre-selected.
struct AddFoodActionSheet: View {
    @Binding var selectedPath: AddFoodPath?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("LOGGEN")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Was hast du gegessen?")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.top, 24)

            VStack(spacing: 12) {
                actionCard(
                    icon: "magnifyingglass",
                    title: "Lebensmittel suchen",
                    subtitle: "Lokal + OpenFoodFacts",
                    tint: Color.seaGlass,
                    path: .search
                )
                actionCard(
                    icon: "barcode.viewfinder",
                    title: "Barcode scannen",
                    subtitle: "Kamera",
                    tint: MealType.dinner.pair.bg,
                    path: .barcode
                )
                actionCard(
                    icon: "bolt.fill",
                    title: "Nur Kalorien",
                    subtitle: "Quick-Add",
                    tint: MealType.breakfast.pair.bg,
                    path: .quick
                )
                actionCard(
                    icon: "book.fill",
                    title: "Rezept loggen",
                    subtitle: "Gespeicherte Mahlzeit",
                    tint: MealType.snack.pair.bg,
                    path: .recipe
                )
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 24)
        }
        .background(Color.bgPrimary.ignoresSafeArea())
    }

    private func actionCard(
        icon: String,
        title: String,
        subtitle: String,
        tint: Color,
        path: AddFoodPath
    ) -> some View {
        Button {
            selectedPath = path
            dismiss()
        } label: {
            HStack(spacing: 14) {
                LetterTile(systemImage: icon, tint: tint, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.appHeadline)
                        .foregroundStyle(Color.textPrimary)
                    Text(subtitle)
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.textTertiary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    AddFoodActionSheet(selectedPath: .constant(nil))
}
