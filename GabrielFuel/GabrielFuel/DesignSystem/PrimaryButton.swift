import SwiftUI

/// Styles a Text/Button as the canonical seaGlass primary CTA: luminous
/// tinted Liquid Glass fill, WCAG-compliant adaptive ink (`Color.onAccent`),
/// 14pt continuous radius, and specular top rim.
struct PrimaryCTAStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.appHeadline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(Color.onAccent)
            .tintedGlassAction(Color.seaGlass, cornerRadius: AppRadius.button)
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.button, style: .continuous))
    }
}

extension View {
    /// Apply the canonical seaGlass primary CTA chrome (used in OnboardingFlow,
    /// Tier1/Tier2 onboarding, sub-sheets, etc.).
    func primaryCTAStyle() -> some View {
        modifier(PrimaryCTAStyle())
    }
}
