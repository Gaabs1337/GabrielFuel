import SwiftUI
import SwiftData

/// Stats tab — Wave-3 tile-grid redesign (Yazio-style).
///
/// Layout:
///   Hero header → 2-column tile grid → tap any tile to push detail
///
/// Each tile shows a single headline value answering the most-likely "what's
/// my state right now" question for its category. Drill-down via NavigationLink
/// to a focused detail view with its own TimeRange picker and the deeper cards.
struct StatsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [LogEntry]
    @Query private var weightEntries: [WeightEntry]
    @Query private var settings: [UserSettings]

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 2) {
                        Text("STATISTIKEN")
                            .font(.appPill).tracking(1.5)
                            .foregroundStyle(Color.seaGlass)
                        Text("Verlauf")
                            .font(.appTitle)
                            .foregroundStyle(Color.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    StatsTileGrid(
                        entries: entries,
                        weights: weightEntries,
                        settings: currentSettings
                    )
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .navigationDestination(for: StatsTileRoute.self) { route in
                StatsDetailRouter(route: route)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
        }
    }
}
