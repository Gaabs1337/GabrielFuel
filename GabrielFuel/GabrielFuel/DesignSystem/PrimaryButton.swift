import SwiftUI

/// Styles a Text/Button as the canonical seaGlass primary CTA: filled background,
/// white foreground, 14pt continuous radius, 14pt vertical padding, soft glow shadow.
struct PrimaryCTAStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.appHeadline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.seaGlass)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: Color.seaGlass.opacity(0.25), radius: 14, y: 6)
    }
}

extension View {
    /// Apply the canonical seaGlass primary CTA chrome (used in OnboardingFlow,
    /// Tier1/Tier2 onboarding, sub-sheets, etc.).
    func primaryCTAStyle() -> some View {
        modifier(PrimaryCTAStyle())
    }
}
