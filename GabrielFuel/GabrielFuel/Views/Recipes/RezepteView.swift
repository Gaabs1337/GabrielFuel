import SwiftUI
import SwiftData

/// Top-level Rezepte tab. Promoted from the second segment of the old
/// food-database tab (dropped in Stage 10A). Acts as a hero-header wrapper around
/// the existing `RecipeListView`, which ships the recipe-builder sheet and swipe
/// actions. The top-level create action lives beside the title so every main tab
/// starts on the same visual baseline.
///
/// Phase 3C added a smart-suggestions block at the top: when the user has eaten
/// the same combo of foods on 3+ distinct days in the past 14, we surface a
/// card with a "Speichern" CTA that opens RecipeBuilder pre-filled.
struct RezepteView: View {
    private struct QuickLogNotice: Identifiable {
        let id = UUID()
        let entry: LogEntry
        let message: String
    }

    private struct RecipeSeed: Identifiable {
        let id = UUID()
        let foods: [FoodItem]
    }

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Query private var entries: [LogEntry]
    @Query private var recipes: [Recipe]
    @Query private var foodItems: [FoodItem]
    @Query private var settings: [UserSettings]
    @State private var recipeSeed: RecipeSeed?
    @State private var showBuilder = false
    @State private var quickLogNotice: QuickLogNotice?
    @State private var undoTask: Task<Void, Never>?
    @State private var persistenceError: String?

    init() {
        // RecipeSuggestionsList scans a 14-day window; keep a 30-day buffer so
        // multi-year logs never load on the Rezepte tab even if left open across days.
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? .distantPast
        _entries = Query(filter: #Predicate<LogEntry> { $0.date >= cutoff })
    }

    private var currentSettings: UserSettings {
        modelContext.ensuredUserSettings(from: settings)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 0) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Mahlzeiten")
                                .font(.appHero)
                                .foregroundStyle(Color.textPrimary)
                            Text("Vorlagen und Vorschläge aus deinem Verlauf")
                                .font(.appCaption)
                                .foregroundStyle(Color.textTertiary)
                        }

                        Spacer(minLength: 8)

                        Button(action: { showBuilder = true }) {
                            Image(systemName: "plus")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color.seaGlass)
                                .frame(width: 40, height: 40)
                                .background(Color.bgSecondary.opacity(0.82))
                                .clipShape(Circle())
                                .overlay {
                                    Circle()
                                        .stroke(Color.themeBorder.opacity(0.28), lineWidth: 1)
                                }
                        }
                        .buttonStyle(PremiumPressStyle())
                        .accessibilityLabel("Neue Mahlzeit anlegen")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)

                        RecipeSuggestionsList(
                            entries: entries,
                            existingRecipes: recipes,
                            allFoodItems: foodItems
                        ) { foods in
                            recipeSeed = RecipeSeed(foods: foods)
                        }

                        // No logContext = tapping a recipe opens the edit view (browse mode).
                        RecipeListView(
                            onQuickLogged: { entry, message in
                                presentUndo(for: entry, message: message)
                            },
                            emptyStateStyle: .compact,
                            showsCreateToolbar: false,
                            presentationStyle: .embedded
                        )
                        .frame(minHeight: 96)
                    }
                }

                if let notice = quickLogNotice {
                    MealQuickLogToast(message: notice.message) {
                        undoQuickLog()
                    }
                    .padding(.horizontal, 16)
                    // The tab ends at the tab bar; clear the FAB above it.
                    .padding(.bottom, 24)
                    .zIndex(10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: quickLogNotice?.id)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $recipeSeed) { seed in
                RecipeBuilderView(seedFoodItems: seed.foods)
            }
            .sheet(isPresented: $showBuilder) {
                RecipeBuilderView()
            }
            .alert("Änderung konnte nicht gespeichert werden", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) { persistenceError = nil }
            } message: {
                Text(persistenceError ?? "Bitte versuche es erneut.")
            }
            .onDisappear {
                undoTask?.cancel()
                undoTask = nil
                quickLogNotice = nil
            }
        }
    }

    private func presentUndo(for entry: LogEntry, message: String) {
        undoTask?.cancel()
        let notice = QuickLogNotice(entry: entry, message: message)
        quickLogNotice = notice
        undoTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if quickLogNotice?.id == notice.id {
                    quickLogNotice = nil
                }
            }
        }
    }

    private func undoQuickLog() {
        guard let notice = quickLogNotice else { return }
        undoTask?.cancel()
        guard FoodLogger.delete(
            [notice.entry],
            context: modelContext,
            healthKit: healthKitService,
            settings: currentSettings
        ) else {
            persistenceError = "Das Rückgängigmachen konnte nicht gespeichert werden. Bitte versuche es erneut."
            return
        }
        quickLogNotice = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

private struct MealQuickLogToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.seaGlass)
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Rückgängig", action: onUndo)
                .font(.appBody.weight(.semibold))
                .foregroundStyle(Color.seaGlass)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.themeBorder.opacity(0.34), lineWidth: 0.5)
        }
        .shadow(color: Color.seaGlass.opacity(0.12), radius: 16, x: 0, y: 6)
        .accessibilityElement(children: .contain)
    }
}

#Preview {
    RezepteView()
        .modelContainer(for: [Recipe.self, FoodItem.self, LogEntry.self], inMemory: true)
}
