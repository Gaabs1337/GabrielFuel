import SwiftUI
import UIKit

/// Generic bottom-sheet single-select picker with Clarity v2.2 translucent
/// sheet chrome, haptic selection feedback, and seaGlass checkmark styling.
struct SelectionSheet<Value: Hashable>: View {
    let overline: String?
    let title: String
    let options: [(value: Value, label: String)]
    @Binding var selected: Value

    @Environment(\.dismiss) private var dismiss

    init(
        overline: String? = nil,
        title: String,
        options: [(Value, String)],
        selected: Binding<Value>
    ) {
        self.overline = overline
        self.title = title
        self.options = options.map { (value: $0.0, label: $0.1) }
        self._selected = selected
    }

    var body: some View {
        VStack(spacing: 14) {
            Capsule()
                .fill(Color.textTertiary.opacity(0.35))
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            VStack(spacing: 4) {
                if let overline {
                    Text(overline.uppercased())
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlassOnTint)
                }
                Text(title)
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                        optionRow(value: option.value, label: option.label)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .softScrollEdge()
        }
        .presentationCornerRadius(28)
        .presentationBackground(.regularMaterial)
    }

    @ViewBuilder
    private func optionRow(value: Value, label: String) -> some View {
        let isActive = selected == value
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            selected = value
            dismiss()
        } label: {
            HStack {
                Text(label)
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.seaGlassOnTint)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous)
                    .fill(isActive ? Color.seaGlass.opacity(0.12) : Color.surface1.opacity(0.75))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous)
                            .strokeBorder(
                                isActive ? Color.seaGlass.opacity(0.30) : Color.hairline,
                                lineWidth: 0.5
                            )
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.98))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

#Preview {
    Color.bgPrimary
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            SelectionSheet(
                overline: "EINSTELLUNG",
                title: "Fasten-Plan",
                options: [
                    (16, "16:8 · Klassiker"),
                    (18, "18:6 · Fortgeschritten"),
                    (20, "20:4 · Krieger")
                ],
                selected: .constant(16)
            )
            .presentationDetents([.height(420)])
        }
}
