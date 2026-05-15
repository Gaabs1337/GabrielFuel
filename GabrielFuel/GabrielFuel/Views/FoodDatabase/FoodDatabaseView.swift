import SwiftUI
import SwiftData

/// Top-level segment in FoodDatabaseView — switches between the foods list and the recipes list.
enum FoodDatabaseSegment: String, CaseIterable {
    case foods = "Lebensmittel"
    case recipes = "Rezepte"
}

struct FoodDatabaseView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodItem.name) private var allItems: [FoodItem]
    @State private var viewModel = FoodDatabaseViewModel()
    @State private var showNewItem = false
    @State private var itemToEdit: FoodItem?
    @State private var segment: FoodDatabaseSegment = .foods

    private var favorites: [FoodItem] { viewModel.favorites(from: allItems) }
    private var searchResults: [FoodItem] {
        viewModel.searchText.isEmpty ? allItems : viewModel.search(localItems: allItems, isConnected: true)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Hero header — overline reflects the active segment, title stays stable.
                VStack(spacing: 4) {
                    Text(segment == .foods ? "LEBENSMITTEL" : "REZEPTE")
                        .font(.appPill).tracking(1.5)
                        .foregroundStyle(Color.seaGlass)
                        .contentTransition(.opacity)
                    Text("Datenbank")
                        .font(.appHero)
                        .foregroundStyle(Color.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .animation(.easeInOut(duration: 0.2), value: segment)

                // Segmented control (Lebensmittel / Rezepte) — Picker(.segmented) preserved for Stage 5.
                Picker("Bereich", selection: $segment) {
                    ForEach(FoodDatabaseSegment.allCases, id: \.self) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 8)

                switch segment {
                case .foods:
                    foodsList
                case .recipes:
                    // No logContext = tapping a recipe opens the edit view (browse mode).
                    RecipeListView()
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private var foodsList: some View {
        Group {
            if allItems.isEmpty && viewModel.searchText.isEmpty {
                FoodDatabaseEmptyState { showNewItem = true }
            } else {
                VStack(spacing: 0) {
                    SearchField(text: $viewModel.searchText, placeholder: "Lebensmittel suchen")
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)

                    List {
                        if !favorites.isEmpty && viewModel.searchText.isEmpty {
                            Section("Favoriten") {
                                ForEach(favorites) { item in
                                    FoodItemDatabaseRow(item: item) {
                                        itemToEdit = item
                                    } onToggleFavorite: {
                                        item.isFavorite.toggle()
                                        item.updatedAt = Date()
                                    }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            modelContext.delete(item)
                                        } label: {
                                            Label("Löschen", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }

                        let visible = searchResults.filter { !$0.isFavorite || !viewModel.searchText.isEmpty }
                        if visible.isEmpty && !viewModel.searchText.isEmpty {
                            Section {
                                VStack(spacing: 6) {
                                    Text("Keine Treffer für \u{201E}\(viewModel.searchText)\u{201C}")
                                        .font(.appBody)
                                        .foregroundStyle(Color.textSecondary)
                                    Text("Über das + auf der Startseite kannst du online suchen, scannen oder eigene Einträge anlegen.")
                                        .font(.appCaption)
                                        .foregroundStyle(Color.textTertiary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                                .listRowBackground(Color.clear)
                            }
                        } else {
                            Section(viewModel.searchText.isEmpty ? "Alle Lebensmittel" : "Ergebnisse") {
                                ForEach(visible) { item in
                                    FoodItemDatabaseRow(item: item) {
                                        itemToEdit = item
                                    } onToggleFavorite: {
                                        item.isFavorite.toggle()
                                        item.updatedAt = Date()
                                    }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            modelContext.delete(item)
                                        } label: {
                                            Label("Löschen", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: { showNewItem = true }) {
                    Image(systemName: "plus")
                        .foregroundStyle(Color.seaGlass)
                }
            }
        }
        .sheet(isPresented: $showNewItem) {
            NewFoodItemView { _ in showNewItem = false }
        }
        .sheet(item: $itemToEdit) { item in
            FoodItemDetailView(item: item)
        }
    }
}

struct FoodDatabaseEmptyState: View {
    let onAdd: () -> Void
    @State private var appear = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.seaGlass.opacity(0.06))
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(Color.seaGlassDim)
                    .frame(width: 86, height: 86)
                Image(systemName: "cabinet")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Color.seaGlass.opacity(0.55))
            }
            .scaleEffect(appear ? 1 : 0.75)
            .opacity(appear ? 1 : 0)

            VStack(spacing: 6) {
                Text("Deine Lebensmittel-Sammlung")
                    .font(.appHeadline)
                    .foregroundStyle(Color.textPrimary.opacity(0.7))
                Text("Was du auf der Startseite suchst oder scannst, landet automatisch hier.\n\nEigene Einträge kannst du auch jederzeit manuell anlegen.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 8)

            Button(action: onAdd) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("Eigenes anlegen")
                        .font(.appHeadline)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 13)
                .background(Color.seaGlass)
                .clipShape(Capsule())
                .shadow(color: Color.seaGlass.opacity(0.35), radius: 8, y: 4)
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 12)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.05)) {
                appear = true
            }
        }
    }
}

struct FoodItemDatabaseRow: View {
    let item: FoodItem
    let onEdit: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            FoodThumbnail(foodName: item.name, mealContext: nil, size: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.appBody)
                    .foregroundStyle(Color.textPrimary)
                Text("\(Int(item.caloriesPerServing)) kcal · \(Int(item.servingSize))\(item.servingUnit)")
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                if let p = item.proteinPerServing, let c = item.carbsPerServing, let f = item.fatPerServing {
                    Text("P: \(Int(p))g · KH: \(Int(c))g · F: \(Int(f))g")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            Spacer()
            Button(action: onToggleFavorite) {
                Image(systemName: item.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(item.isFavorite ? Color.seaGlass : Color.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .onTapGesture { onEdit() }
    }
}
