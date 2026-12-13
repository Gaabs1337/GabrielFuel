import SwiftUI

/// Custom Specular Glass search field replacing iOS `.searchable(...)` so the
/// look matches Clarity v2.2 with zero-GPU-backdrop scrolling performance,
/// 44pt clear tap target, and optional inline barcode scanner trigger.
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
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.textTertiary)
                .accessibilityHidden(true)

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
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.textTertiary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -12)
                .padding(.trailing, onScan == nil ? -12 : -8)
                .buttonStyle(.plain)
                .accessibilityLabel("Suche löschen")
                .transition(.scale.combined(with: .opacity))
            }

            if let onScan {
                Button(action: onScan) {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.seaGlassOnTint)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -12)
                .padding(.trailing, -10)
                .buttonStyle(.plain)
                .accessibilityLabel("Barcode scannen")
                .accessibilityIdentifier("addfood.scan")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .specularGlassSurface(in: Capsule(style: .continuous))
        .overlay {
            if isFocused {
                Capsule(style: .continuous)
                    .strokeBorder(Color.seaGlass.opacity(0.55), lineWidth: 1.2)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: isFocused)
        .animation(.easeInOut(duration: 0.15), value: text.isEmpty)
    }
}

#Preview {
    VStack(spacing: 16) {
        SearchField(text: .constant(""), placeholder: "Lebensmittel suchen")
        SearchField(text: .constant("Haferflocken"), placeholder: "Lebensmittel suchen", onScan: {})
    }
    .padding()
    .background(Color.bgPrimary)
}
