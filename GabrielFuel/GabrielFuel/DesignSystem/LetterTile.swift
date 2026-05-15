import SwiftUI

/// Square tile with a tinted gradient background + glyph + hairline edge.
/// Foundational building block for settings rows, onboarding bullets, etc.
struct LetterTile: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [tint.opacity(0.20), tint.opacity(0.10)],
                startPoint: .top, endPoint: .bottom
            )
            .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            Image(systemName: systemImage)
                .font(.system(size: size * 0.55, weight: .heavy))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
    }
}

#Preview {
    HStack(spacing: 12) {
        LetterTile(systemImage: "scalemass.fill", tint: .seaGlass)
        LetterTile(systemImage: "heart.fill", tint: .healthKitRed)
        LetterTile(systemImage: "bell.fill", tint: .seaGlass, size: 48)
    }
    .padding()
}
