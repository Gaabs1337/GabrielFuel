import SwiftUI

/// Reusable bottom-sheet confirmation, replacing iOS system `.alert` /
/// `.confirmationDialog` with Clarity v2.2 Liquid Glass chrome, measured
/// Dynamic-Type-safe height, and a double-tap guard.
struct ConfirmSheet: View {
    enum ActionRole {
        case primary    // seaGlass filled
        case neutral    // Liquid Glass neutral
        case destructive
    }

    struct Action {
        let label: String
        let role: ActionRole
        let handler: () -> Void
    }

    let title: String
    let message: String?
    let actions: [Action]

    @Environment(\.dismiss) private var dismiss
    /// Guards against double-taps while the sheet is animating out — firing a
    /// destructive or save handler twice could corrupt or duplicate state.
    @State private var didFire = false
    @State private var contentHeight: CGFloat = 260

    init(title: String, message: String? = nil, actions: [Action]) {
        self.title = title
        self.message = message
        self.actions = actions
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Capsule()
                    .fill(Color.textTertiary.opacity(0.35))
                    .frame(width: 36, height: 4)
                    .padding(.top, 10)

                VStack(spacing: 6) {
                    Text(title)
                        .font(.appTitle)
                        .foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    if let message {
                        Text(message)
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 2)

                VStack(spacing: 10) {
                    ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                        actionButton(action)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 26)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(max(contentHeight, 220)), .medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(28)
        .presentationBackground(.regularMaterial)
    }

    @ViewBuilder
    private func actionButton(_ action: Action) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous)
        Button {
            guard !didFire else { return }
            didFire = true
            action.handler()
            dismiss()
        } label: {
            Text(action.label)
                .font(.appButton)
                .foregroundStyle(foreground(for: action.role))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .modifier(ConfirmActionSurface(role: action.role, shape: shape))
                .contentShape(shape)
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.98))
    }

    private func foreground(for role: ActionRole) -> Color {
        switch role {
        case .primary:     return Color.onAccent
        case .neutral:     return Color.textPrimary
        case .destructive: return Color.destructive
        }
    }
}

private struct ConfirmActionSurface: ViewModifier {
    let role: ConfirmSheet.ActionRole
    let shape: RoundedRectangle

    @ViewBuilder
    func body(content: Content) -> some View {
        switch role {
        case .primary:
            content.tintedGlassAction(Color.seaGlass, cornerRadius: AppRadius.button)
        case .neutral:
            content.liquidGlassInteractive(in: shape)
        case .destructive:
            content.background(
                shape
                    .fill(Color.destructive.opacity(0.12))
                    .overlay(
                        shape.strokeBorder(Color.destructive.opacity(0.28), lineWidth: 0.75)
                    )
            )
        }
    }
}

#Preview {
    Color.bgPrimary
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            ConfirmSheet(
                title: "Alle Daten löschen?",
                message: "Dein Tagebuch, Gewicht und Rezepte werden dauerhaft entfernt.",
                actions: [
                    .init(label: "Alle Daten löschen", role: .destructive, handler: {}),
                    .init(label: "Abbrechen", role: .neutral, handler: {})
                ]
            )
        }
}
