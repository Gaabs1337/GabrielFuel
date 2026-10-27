import SwiftUI

/// Custom search field replacing iOS `.searchable(...)` so the look matches
/// the rest of the design system: rounded capsule, hairline stroke, heavy
/// rounded glyph + typography.
struct SearchField: View {
    @Binding var text: String
    let placeholder: String
    /// Optional a11y id applied to the *inner* TextField so UI tests can target
    /// the field directly (`app.textFields[fieldIdentifier]`). Left nil at every
    /// call site except the food search, so only that field gets a stable id.
    var fieldIdentifier: String? = nil
    /// When set, a barcode button sits at the trailing end of the field.
    var onScan: (() -> Void)? = nil
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Color.textTertiary)

            TextField(placeholder, text: $text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.textPrimary)
                .submitLabel(.search)
                .focused($isFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier(fieldIdentifier ?? "")

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(Color.textTertiary)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }

            if let onScan {
                Button(action: onScan) {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.seaGlass)
                        .frame(minWidth: 36, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Barcode scannen")
                .accessibilityIdentifier("addfood.scan")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule(style: .continuous)
                .fill(Color.bgSecondary)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            isFocused ? Color.seaGlass.opacity(0.45) : Color.white.opacity(0.06),
                            lineWidth: isFocused ? 1 : 0.5
                        )
                )
        )
        .animation(.easeInOut(duration: 0.15), value: isFocused)
        .animation(.easeInOut(duration: 0.15), value: text.isEmpty)
    }
}

#Preview {
    VStack(spacing: 16) {
        SearchField(text: .constant(""), placeholder: "Übung suchen")
        SearchField(text: .constant("Bench"), placeholder: "Übung suchen")
    }
    .padding()
    .background(Color.bgPrimary)
}
