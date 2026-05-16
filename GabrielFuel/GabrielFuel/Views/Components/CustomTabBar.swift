import SwiftUI

/// Flat 4-tab bar. Stage 10A dropped the elevated centre "+" — per-meal "+"
/// buttons in `MealSlotView` are the primary logging affordance and require
/// fewer taps than centre "+" + action sheet routing. Tab tags are now a
/// contiguous 0/1/2/3 (no skipped slot).
struct CustomTabBar: View {
    @Binding var selectedTab: Int

    private let tabs: [(icon: String, label: String, tag: Int)] = [
        ("house.fill",              "Heute",   0),
        ("chart.bar.fill",          "Stats",   1),
        // Audit fix P-3: fork.knife.circle.fill is more semantically "recipes"
        // than book.fill (which reads as "diary" in this context).
        ("fork.knife.circle.fill",  "Rezepte", 2),
        ("gearshape.fill",          "Profil",  3),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.tag) { tab in
                tabButton(icon: tab.icon, label: tab.label, tag: tab.tag)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(
            Color.bgPrimary
                .overlay(
                    Rectangle()
                        .fill(Color.themeBorder)
                        .frame(height: 0.5),
                    alignment: .top
                )
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabButton(icon: String, label: String, tag: Int) -> some View {
        Button {
            selectedTab = tag
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 18, weight: .heavy))
                Text(label)
                    .font(.appPill)
                    .tracking(0.3)
                    .lineLimit(1)
            }
            .foregroundStyle(selectedTab == tag ? Color.seaGlass : Color.textTertiary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selectedTab == tag ? [.isButton, .isSelected] : .isButton)
    }
}

#Preview {
    VStack {
        Spacer()
        CustomTabBar(selectedTab: .constant(0))
    }
}
