import SwiftUI

/// Reusable bottom-sheet confirmation, replacing iOS system `.alert` /
/// `.confirmationDialog` so the dialog can match the rest of the app's
/// design language (rounded heavy typo, hairline strokes, seaGlass accent).
///
/// Use as a `.sheet(isPresented:)` content. Each action declares a label
/// and a role; .destructive renders red, .cancel renders neutral, default
/// renders seaGlass.
struct ConfirmSheet: View {
    enum ActionRole {
        case primary    // seaGlass filled
        case neutral    // grey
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

    init(title: String, message: String? = nil, actions: [Action]) {
        self.title = title
        self.message = message
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 18) {
            // Grabber
            Capsule()
                .fill(Color.themeBorder)
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        Text(title)
                            .font(.appTitle)
                            .foregroundStyle(Color.textPrimary)
                            .multilineTextAlignment(.center)
                        if let message {
                            Text(message)
                                .font(.appBody)
                                .foregroundStyle(Color.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(2)
                                .padding(.horizontal, 16)
                        }
                    }
                    .padding(.top, 4)

                    VStack(spacing: 10) {
                        ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                            actionButton(action)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.bgPrimary)
        .presentationDetents([.height(estimatedHeight), .medium])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(24)
    }

    private var estimatedHeight: CGFloat {
        let base: CGFloat = 120 + (message != nil ? 40 : 0)
        return base + CGFloat(actions.count) * 60
    }

    @ViewBuilder
    private func actionButton(_ action: Action) -> some View {
        Button {
            action.handler()
            dismiss()
        } label: {
            Text(action.label)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(foreground(for: action.role))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(background(for: action.role))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(stroke(for: action.role), lineWidth: 0.5)
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private func foreground(for role: ActionRole) -> Color {
        switch role {
        case .primary:     return Color.bgPrimary
        case .neutral:     return Color.textPrimary
        case .destructive: return Color.warningRed
        }
    }

    private func background(for role: ActionRole) -> Color {
        switch role {
        case .primary:     return Color.seaGlass
        case .neutral:     return Color.bgSecondary
        case .destructive: return Color.warningRed.opacity(0.10)
        }
    }

    private func stroke(for role: ActionRole) -> Color {
        switch role {
        case .primary:     return Color.white.opacity(0.18)
        case .neutral:     return Color.themeBorder.opacity(0.6)
        case .destructive: return Color.warningRed.opacity(0.30)
        }
    }
}

#Preview {
    Color.bgPrimary
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            ConfirmSheet(
                title: "Workout beenden?",
                message: nil,
                actions: [
                    .init(label: "Speichern & beenden", role: .primary, handler: {}),
                    .init(label: "Verwerfen", role: .destructive, handler: {}),
                    .init(label: "Weiter trainieren", role: .neutral, handler: {})
                ]
            )
        }
}
