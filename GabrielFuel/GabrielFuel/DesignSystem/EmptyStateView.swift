import SwiftUI

struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String?
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 22) {
            // Hero badge — duotone gradient mirrors the rest of the design system.
            ZStack {
                LinearGradient(
                    colors: [Color.seaGlass.opacity(0.20), Color.seaGlass.opacity(0.10)],
                    startPoint: .top, endPoint: .bottom
                )
                .clipShape(Circle())
                Image(systemName: icon)
                    .font(.system(size: 40, weight: .heavy))
                    .foregroundStyle(Color.seaGlass)
                    .symbolRenderingMode(.hierarchical)
            }
            .frame(width: 110, height: 110)
            .overlay(
                Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .shadow(color: Color.seaGlass.opacity(0.18), radius: 18, x: 0, y: 6)

            VStack(spacing: 10) {
                Text(title)
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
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
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.bgPrimary)
                        .padding(.horizontal, 32)
                        .padding(.vertical, 14)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.seaGlass)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .shadow(color: Color.seaGlass.opacity(0.22), radius: 14, x: 0, y: 5)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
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
        icon: "clock",
        title: "Noch kein Training",
        subtitle: "Beende dein erstes Workout um deine Trainingshistorie hier zu sehen.",
        actionTitle: "Workout starten",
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
