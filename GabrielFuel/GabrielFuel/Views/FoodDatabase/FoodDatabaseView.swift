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
                Picker("Bereich", selection: $segment) {
                    ForEach(FoodDatabaseSegment.allCases, id: \.self) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 4)

                switch segment {
                case .foods:
                    foodsList
                case .recipes:
                    // No logContext = tapping a recipe opens the edit view (browse mode).
                    RecipeListView()
                }
            }
            .navigationTitle(segment == .foods ? "Lebensmittel" : "Rezepte")
        }
    }

    @ViewBuilder
    private var foodsList: some View {
        Group {
            if allItems.isEmpty && viewModel.searchText.isEmpty {
                FoodDatabaseEmptyState { showNewItem = true }
            } else {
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
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text("Über das + auf der Startseite kannst du online suchen, scannen oder eigene Einträge anlegen.")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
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
                .searchable(text: $viewModel.searchText, prompt: "Lebensmittel suchen…")
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: { showNewItem = true }) {
                    Image(systemName: "plus")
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
                    .fill(Color.orange.opacity(0.06))
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(Color.orange.opacity(0.1))
                    .frame(width: 86, height: 86)
                Image(systemName: "cabinet")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.orange.opacity(0.55))
            }
            .scaleEffect(appear ? 1 : 0.75)
            .opacity(appear ? 1 : 0)

            VStack(spacing: 6) {
                Text("Deine Lebensmittel-Sammlung")
                    .font(.headline)
                    .foregroundStyle(.primary.opacity(0.7))
                Text("Was du auf der Startseite suchst oder scannst, landet automatisch hier.\n\nEigene Einträge kannst du auch jederzeit manuell anlegen.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 13)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#FF9A00"), Color(hex: "#FF6B00")],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .clipShape(Capsule())
                .shadow(color: Color(hex: "#FF9A00").opacity(0.35), radius: 8, y: 4)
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
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline)
                Text("\(Int(item.caloriesPerServing)) kcal · \(Int(item.servingSize))\(item.servingUnit)")
                    .font(.caption).foregroundStyle(.secondary)
                if let p = item.proteinPerServing, let c = item.carbsPerServing, let f = item.fatPerServing {
                    Text("P: \(Int(p))g · KH: \(Int(c))g · F: \(Int(f))g")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button(action: onToggleFavorite) {
                Image(systemName: item.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(.yellow)
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .onTapGesture { onEdit() }
    }
}
