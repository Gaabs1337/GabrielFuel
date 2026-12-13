import SwiftUI
import UIKit

/// Clarity v2.2 floating Liquid Glass tab dock with centre "+" quick-log FAB.
/// The Liquid Glass layer lives strictly in `.background` behind the interactive
/// buttons so iOS 26/27's GlassEffect compositor never caches or freezes the
/// active-tab highlight color.
struct CustomTabBar: View {
    @Binding var selectedTab: Int
    /// Centre-FAB action — parent presents the global AddFoodSheet.
    var onAddTapped: () -> Void = {}

    private let leftTabs: [(icon: String, activeIcon: String, label: String, tag: Int)] = [
        ("house",     "house.fill",     "Heute", 0),
        ("chart.bar", "chart.bar.fill", "Stats", 1),
    ]
    private let rightTabs: [(icon: String, activeIcon: String, label: String, tag: Int)] = [
        ("fork.knife.circle", "fork.knife.circle.fill", "Mahlzeiten", 2),
        ("gearshape",         "gearshape.fill",         "Mehr",       3),
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(leftTabs, id: \.tag) { tab in
                tabButton(icon: tab.icon, activeIcon: tab.activeIcon, label: tab.label, tag: tab.tag)
            }
            addButton
            ForEach(rightTabs, id: \.tag) { tab in
                tabButton(icon: tab.icon, activeIcon: tab.activeIcon, label: tab.label, tag: tab.tag)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background {
            Capsule(style: .continuous)
                .fill(Color.bgPrimary.opacity(0.28))
                .liquidGlassSurface(in: Capsule(style: .continuous))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, max(10, bottomSafeAreaInset - 6))
        .background(alignment: .bottom) {
            LinearGradient(
                colors: [Color.bgPrimary.opacity(0), Color.bgPrimary.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 54)
            .allowsHitTesting(false)
        }
    }

    private var bottomSafeAreaInset: CGFloat {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.windows.first(where: \.isKeyWindow) })
            .first
        else { return 12 }
        return max(12, window.safeAreaInsets.bottom)
    }

    private var addButton: some View {
        Button(action: onAddTapped) {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.onAccent)
                .frame(width: 46, height: 46)
                .background(
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.seaGlass.opacity(0.96), Color.seaGlass],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            Circle().fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.22), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        )
                        .overlay(
                            Circle().strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.42), Color.white.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                        )
                        .shadow(color: Color.seaGlass.opacity(0.32), radius: 8, y: 3)
                )
                .contentShape(Circle())
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.93))
        .padding(.horizontal, 4)
        .accessibilityLabel("Essen loggen")
        .accessibilityIdentifier("fab.add")
    }

    private func tabButton(icon: String, activeIcon: String, label: String, tag: Int) -> some View {
        let isActive = selectedTab == tag
        return Button {
            if !isActive {
                UISelectionFeedbackGenerator().selectionChanged()
            }
            selectedTab = tag
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isActive ? activeIcon : icon)
                    .font(.system(size: 18, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? Color.seaGlassOnTint : Color.textSecondary)
                    .frame(height: 21)
                Text(label)
                    .font(.caption2.weight(isActive ? .semibold : .medium))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(isActive ? Color.seaGlassOnTint : Color.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 2)
            .background {
                if isActive {
                    Capsule(style: .continuous)
                        .fill(Color.seaGlass.opacity(0.18))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.95))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint("Tab öffnen")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}

#Preview {
    VStack {
        Spacer()
        CustomTabBar(selectedTab: .constant(0))
    }
    .background(Color.bgPrimary)
}
