import SwiftUI

/// Action-centred custom tab bar. Replaces SwiftUI's default `TabView` chrome
/// so the centre "+" button can sit elevated above the four flat tabs and
/// trigger the `AddFoodActionSheet`. Tab tags intentionally skip 2 (reserved
/// for the centre "+", which is not a selectable tab).
struct CustomTabBar: View {
    @Binding var selectedTab: Int
    @Binding var showAddSheet: Bool

    var body: some View {
        HStack(spacing: 0) {
            tabButton(icon: "house.fill",     label: "Heute",         tag: 0)
            tabButton(icon: "chart.bar.fill", label: "Statistiken",   tag: 1)

            centerButton

            tabButton(icon: "fork.knife",      label: "Lebensmittel",  tag: 3)
            tabButton(icon: "gearshape.fill",  label: "Einstellungen", tag: 4)
        }
        .padding(.horizontal, 4)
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
                    .tracking(0.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(selectedTab == tag ? Color.seaGlass : Color.textTertiary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selectedTab == tag ? [.isButton, .isSelected] : .isButton)
    }

    private var centerButton: some View {
        Button {
            showAddSheet = true
        } label: {
            ZStack {
                Circle()
                    .fill(Color.seaGlass)
                    .frame(width: 56, height: 56)
                    .shadow(color: Color.seaGlass.opacity(0.35), radius: 10, y: 4)
                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .offset(y: -12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lebensmittel hinzufügen")
    }
}

#Preview {
    VStack {
        Spacer()
        CustomTabBar(selectedTab: .constant(0), showAddSheet: .constant(false))
    }
}
