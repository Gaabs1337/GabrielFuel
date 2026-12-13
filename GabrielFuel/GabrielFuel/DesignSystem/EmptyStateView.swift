import SwiftUI

struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String?
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(Color.textTertiary)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(title)
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                }
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.appButton)
                        .foregroundStyle(Color.onAccent)
                        .padding(.horizontal, 32)
                        .frame(minHeight: 50)
                        .tintedGlassAction(Color.seaGlass, cornerRadius: AppRadius.button)
                        .contentShape(RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous))
                }
                .buttonStyle(TactileButtonStyle(pressedScale: 0.97))
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 48)
        .background(Color.bgPrimary)
    }
}

#Preview("With CTA") {
    EmptyStateView(
        icon: "fork.knife",
        title: "Noch nichts geloggt",
        subtitle: "Trage deine erste Mahlzeit ein, um Kalorien und Makros im Blick zu behalten.",
        actionTitle: "Essen loggen",
        action: {}
    )
}

#Preview("Without CTA") {
    EmptyStateView(
        icon: "magnifyingglass",
        title: "Keine Treffer",
        subtitle: "Versuche einen anderen Suchbegriff.",
        actionTitle: nil,
        action: nil
    )
}
