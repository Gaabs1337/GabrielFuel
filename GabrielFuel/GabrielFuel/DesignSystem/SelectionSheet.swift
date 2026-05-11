import SwiftUI

/// Generic bottom-sheet single-select picker, replacing iOS Picker(.menu)
/// system dropdowns so all option pickers across the app share the same
/// rounded-heavy + seaGlass-checkmark visual language.
///
/// Usage:
/// ```swift
/// .sheet(isPresented: $showingPicker) {
///     SelectionSheet(
///         overline: "EINSTELLUNG",
///         title: "Gewichtseinheit",
///         options: WeightUnit.allCases.map { ($0, $0.rawValue) },
///         selected: $weightUnit
///     )
///     .presentationDetents([.height(420)])
/// }
/// ```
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
                .fill(Color.themeBorder)
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            VStack(spacing: 4) {
                if let overline {
                    Text(overline.uppercased())
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlass)
                }
                Text(title)
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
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
        }
        .background(Color.bgPrimary)
    }

    @ViewBuilder
    private func optionRow(value: Value, label: String) -> some View {
        let isActive = selected == value
        Button {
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
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(Color.seaGlass)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isActive ? Color.seaGlass.opacity(0.10) : Color.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isActive ? Color.seaGlass.opacity(0.25) : Color.white.opacity(0.05),
                                lineWidth: 0.5
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    Color.bgPrimary
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            SelectionSheet(
                overline: "EINSTELLUNG",
                title: "Standard-Pausenzeit",
                options: [
                    (30, "30 s"),
                    (60, "60 s"),
                    (90, "90 s"),
                    (120, "2 min"),
                    (180, "3 min")
                ],
                selected: .constant(90)
            )
            .presentationDetents([.height(560)])
        }
}
