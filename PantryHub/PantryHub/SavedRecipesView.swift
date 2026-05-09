import SwiftUI

struct SavedRecipesView: View {
    @Environment(SavedRecipeStore.self) var savedRecipeStore
    @State private var searchText = ""
    @State private var selectedFilter: RecipeFilter = .all
    @State private var selectedRecipe: SavedRecipe? = nil

    enum RecipeFilter: String, CaseIterable {
        case all = "All"
        case breakfast = "Breakfast"
        case lunch = "Lunch"
        case dinner = "Dinner"
        case snacks = "Snacks"
    }

    private var filteredRecipes: [SavedRecipe] {
        var list = savedRecipeStore.recipes
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        switch selectedFilter {
        case .all: break
        case .breakfast: list = list.filter { $0.mealType == .breakfast }
        case .lunch: list = list.filter { $0.mealType == .lunch }
        case .dinner: list = list.filter { $0.mealType == .dinner }
        case .snacks: list = list.filter { $0.mealType == .snacks }
        }
        return list
    }

    var body: some View {
        ZStack {
            Color.phWarmCream.ignoresSafeArea()
            VStack(spacing: 0) {
                searchBar
                filterChips
                recipeGrid
            }
        }
        .sheet(item: $selectedRecipe) { recipe in
            RecipeDetailSheet(recipe: recipe)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Search Bar
    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.phTextHint)
            TextField("Search saved recipes...", text: $searchText)
                .font(.phBody)
                .foregroundStyle(Color.phTextPrimary)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.phTextHint)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.phCard)
        .cornerRadius(Theme.cornerRadius)
        .padding(.horizontal, Theme.padding)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Filter Chips
    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RecipeFilter.allCases, id: \.self) { filter in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.rawValue)
                            .font(.phCaptionMed)
                            .foregroundStyle(selectedFilter == filter ? .white : Color.phTextSecond)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(selectedFilter == filter ? Color.phGreen : Color.phCard)
                            .cornerRadius(Theme.chipCorner)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.chipCorner)
                                    .strokeBorder(selectedFilter == filter ? Color.clear : Color.phBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Recipe Grid
    private var recipeGrid: some View {
        ScrollView(showsIndicators: false) {
            if filteredRecipes.isEmpty {
                emptyState
            } else {
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    spacing: 14
                ) {
                    ForEach(filteredRecipes) { recipe in
                        recipeCard(recipe)
                            .onTapGesture { selectedRecipe = recipe }
                    }
                }
                .padding(.horizontal, Theme.padding)
                .padding(.bottom, 20)
            }
        }
    }

    @ViewBuilder
    private func recipeCard(_ recipe: SavedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Cover
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                    .fill(
                        LinearGradient(
                            colors: [Color.phGreen.opacity(0.7), Color.phGreenMid.opacity(0.4)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 110)

                Text(recipe.emojiCover)
                    .font(.system(size: 50))

                // Match badge
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text("\(recipe.matchPercent)% match")
                            .font(.phMicro)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(matchColor(recipe.matchPercent))
                            .cornerRadius(6)
                            .padding(8)
                    }
                }
            }
            .frame(height: 110)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius))

            // Info
            VStack(alignment: .leading, spacing: 6) {
                Text(recipe.name)
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phTextPrimary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Label(recipe.cookTime, systemImage: "clock")
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextSecond)
                    Label("\(recipe.servings)", systemImage: "person.2")
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextSecond)
                }

                // Tags (meal type + any tags)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if recipe.mealType != .other {
                            Text(recipe.mealType.rawValue)
                                .font(.phMicro)
                                .foregroundStyle(Color.phGreen)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.phGreenLight)
                                .cornerRadius(4)
                        }
                        ForEach(recipe.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.phMicro)
                                .foregroundStyle(Color.phGreen)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.phGreenLight)
                                .cornerRadius(4)
                        }
                    }
                }
            }
            .padding(10)
        }
        .phCard()
    }

    private func matchColor(_ percent: Int) -> Color {
        switch percent {
        case 90...: return Color.phGreen
        case 75..<90: return Color.phOrange
        default: return Color.phRed
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 40)
            Image(systemName: "bookmark.slash")
                .font(.system(size: 52))
                .foregroundStyle(Color.phGreenMid)
            Text("No saved recipes")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
            Text("Recipes you save from the assistant will appear here.")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}

// MARK: - Recipe Detail Sheet
struct RecipeDetailSheet: View {
    let recipe: SavedRecipe
    @Environment(\.dismiss) private var dismiss
    @Environment(PantryStore.self) var pantryStore
    @Environment(SavedRecipeStore.self) var savedRecipeStore
    @Environment(AuthService.self) var authService
    @State private var showCookingSteps = false
    @State private var showDeduction = false
    @State private var lastCookId: UUID?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Hero
                ZStack {
                    LinearGradient(
                        colors: [Color.phGreen.opacity(0.7), Color.phGreenMid.opacity(0.4)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 200)
                    Text(recipe.emojiCover).font(.system(size: 80))
                }
                .frame(height: 200)

                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(recipe.name)
                                .font(.phTitle)
                                .foregroundStyle(Color.phTextPrimary)
                            HStack(spacing: 12) {
                                Label(recipe.cookTime, systemImage: "clock")
                                Label("\(recipe.servings) servings", systemImage: "person.2")
                                Label("\(recipe.matchPercent)% match", systemImage: "checkmark.seal.fill")
                                    .foregroundStyle(Color.phGreen)
                            }
                            .font(.phCaption)
                            .foregroundStyle(Color.phTextSecond)
                        }
                        Spacer()
                        Button {
                            savedRecipeStore.remove(recipe)
                            dismiss()
                        } label: {
                            Image(systemName: "bookmark.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Color.phGreen)
                        }
                    }

                    // Tags
                    if !recipe.tags.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(recipe.tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.phCaptionMed)
                                    .foregroundStyle(Color.phGreen)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.phGreenLight)
                                    .cornerRadius(Theme.chipCorner)
                            }
                        }
                    }

                    Divider()

                    // Ingredients
                    Text("Ingredients")
                        .font(.phTitle2)
                        .foregroundStyle(Color.phTextPrimary)

                    VStack(spacing: 8) {
                        ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { idx, ing in
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(Color.phGreenLight).frame(width: 28, height: 28)
                                    Text("\(idx + 1)")
                                        .font(.phMicro)
                                        .foregroundStyle(Color.phGreen)
                                }
                                Text("\(ing.quantity) \(ing.name)")
                                    .font(.phBody)
                                    .foregroundStyle(Color.phTextPrimary)
                                Spacer()
                            }
                        }
                    }
                    .padding(Theme.padding)
                    .background(Color.phCard)
                    .cornerRadius(Theme.cornerRadius)

                    // Steps
                    Text("Instructions")
                        .font(.phTitle2)
                        .foregroundStyle(Color.phTextPrimary)
                        .padding(.top, 4)

                    VStack(spacing: 12) {
                        ForEach(Array(recipe.steps.enumerated()), id: \.offset) { idx, step in
                            HStack(alignment: .top, spacing: 12) {
                                ZStack {
                                    Circle().fill(Color.phGreen).frame(width: 28, height: 28)
                                    Text("\(idx + 1)")
                                        .font(.phCaptionMed)
                                        .foregroundStyle(.white)
                                }
                                Text(step)
                                    .font(.phBody)
                                    .foregroundStyle(Color.phTextPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(Theme.padding)
                    .background(Color.phCard)
                    .cornerRadius(Theme.cornerRadius)

                    // Cook button
                    Button {
                        showCookingSteps = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "flame.fill")
                            Text("Start Cooking")
                        }
                        .font(.phBodyMed)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.phGreen)
                        .cornerRadius(Theme.cornerRadius)
                    }
                    .padding(.top, 8)
                    .disabled(recipe.steps.isEmpty)
                }
                .padding(Theme.padding)
            }
        }
        .ignoresSafeArea(edges: .top)
        .cookingFlow(
            recipe: recipe.asSuggestedRecipe,
            deductionItems: recipe.deductionItems,
            showCookingSteps: $showCookingSteps,
            showDeduction: $showDeduction,
            lastCookId: $lastCookId
        )
    }
}

#Preview {
    SavedRecipesView()
        .environment(SavedRecipeStore())
        .environment(PantryStore.preview())
        .environment(AuthService())
}
