import SwiftUI

/// 4-tab bar with an elevated centre "+" FAB. Stage 10A dropped the original
/// centre "+" because it routed through an action sheet; this one opens
/// AddFoodSheet directly with a time-of-day meal default, so it's strictly
/// fewer taps than scrolling to a meal slot — the per-slot "+" buttons remain
/// for explicit slot targeting.
struct CustomTabBar: View {
    @Binding var selectedTab: Int
    /// Centre-FAB action — parent presents the global AddFoodSheet.
    var onAddTapped: () -> Void = {}

    private let leftTabs: [(icon: String, label: String, tag: Int)] = [
        ("house.fill",     "Heute", 0),
        ("chart.bar.fill", "Stats", 1),
    ]
    private let rightTabs: [(icon: String, label: String, tag: Int)] = [
        // Meal-template reframe: the tab logs saved meals, not cooking recipes.
        ("fork.knife.circle.fill", "Mahlzeiten", 2),
        ("gearshape.fill",         "Mehr",       3),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(leftTabs, id: \.tag) { tab in
                tabButton(icon: tab.icon, label: tab.label, tag: tab.tag)
            }
            addButton
            ForEach(rightTabs, id: \.tag) { tab in
                tabButton(icon: tab.icon, label: tab.label, tag: tab.tag)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 8)
        // Like the system tab bar: labels stop growing at XL so five items fit.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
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

    private var addButton: some View {
        Button(action: onAddTapped) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.seaGlass, Color.seaGlass.opacity(0.75)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                    .shadow(color: Color.seaGlass.opacity(0.45), radius: 10, y: 4)
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }
            .offset(y: -14)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Essen loggen")
        .accessibilityIdentifier("fab.add")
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
