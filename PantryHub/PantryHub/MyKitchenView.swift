import SwiftUI

struct MyKitchenView: View {
    @Environment(MyKitchenStore.self) var store
    @Environment(PantryStore.self) var pantryStore
    @Environment(SavedRecipeStore.self) var savedRecipeStore
    @Environment(AuthService.self) var authService
    @Binding var searchText: String

    @State private var selectedRecipe: SuggestedRecipe? = nil
    @State private var isLoadingDetail = false

    var body: some View {
        ZStack {
            Color.phWarmCream.ignoresSafeArea()

            if store.isLoading && store.recentlyCooked.isEmpty && store.savedRecipes.isEmpty {
                loadingState
            } else if !searchText.isEmpty {
                searchResultsView
            } else {
                dashboardSections
            }

            if isLoadingDetail {
                Color.black.opacity(0.15).ignoresSafeArea()
                ProgressView()
                    .controlSize(.large)
                    .tint(Color.phGreen)
            }
        }
        .task(id: authService.currentUserId) {
            guard let userId = authService.currentUserId else { return }
            await store.load(userId: userId)
        }
        .sheet(item: $selectedRecipe) { recipe in
            NavigationStack {
                RecipeDetailView(recipe: recipe)
                    .environment(pantryStore)
                    .environment(savedRecipeStore)
                    .environment(authService)
            }
            .presentationDetents([.large])
        }
    }

    // MARK: - Search Results

    private var searchResultsView: some View {
        let results = store.searchResults(query: searchText)
        let hasResults = !results.cooked.isEmpty || !results.saved.isEmpty
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Search Results")
                    .font(.phTitle2)
                    .foregroundStyle(Color.phTextPrimary)
                    .padding(.horizontal, Theme.padding)
                    .padding(.top, 16)

                if !hasResults {
                    Text("No recipes found for \"\(searchText)\"")
                        .font(.phBody)
                        .foregroundStyle(Color.phTextSecond)
                        .padding(.horizontal, Theme.padding)
                } else {
                    if !results.cooked.isEmpty {
                        sectionHeader(title: "Recently Cooked", subtitle: nil)
                        cookedScrollRow(results.cooked)
                    }
                    if !results.saved.isEmpty {
                        sectionHeader(title: "Saved Recipes", subtitle: nil)
                        savedScrollRow(results.saved)
                    }
                }
            }
            .padding(.bottom, 20)
        }
    }

    // MARK: - Dashboard Sections

    private var dashboardSections: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                if !store.recentlyCooked.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeader(
                            title: "Recently cooked",
                            subtitle: "Your latest creations"
                        )
                        cookedScrollRow(store.recentlyCooked)
                    }
                }

                if !store.savedRecipes.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeader(
                            title: "Saved recipes",
                            subtitle: "Recipes you bookmarked"
                        )
                        savedScrollRow(store.savedRecipes)
                    }
                }

                if store.recentlyCooked.isEmpty && store.savedRecipes.isEmpty && !store.isLoading {
                    emptyState
                }

                Spacer().frame(height: 20)
            }
            .padding(.top, 16)
        }
    }

    // MARK: - Section Components

    private func sectionHeader(title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
            }
        }
        .padding(.horizontal, Theme.padding)
    }

    private func cookedScrollRow(_ entries: [CookedRecipeEntry]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(entries) { entry in
                    let badge: MyKitchenCardBadgeType = {
                        if let r = entry.rating, r > 0 {
                            return .rating(stars: r)
                        }
                        return .lastCooked(date: entry.cookedAt)
                    }()

                    MyKitchenCardView(
                        title: entry.recipeName,
                        emojiCover: entry.emojiCover,
                        cookTime: entry.cookTime,
                        imageUrl: entry.imageUrl,
                        badgeType: badge
                    ) {
                        Task { await openCookedRecipe(entry) }
                    }
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.bottom, 8)
        }
    }

    private func savedScrollRow(_ recipes: [SavedRecipe]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(recipes) { recipe in
                    MyKitchenCardView(
                        title: recipe.name,
                        emojiCover: recipe.emojiCover,
                        cookTime: recipe.cookTime,
                        imageUrl: nil,
                        badgeType: .tags(recipe.tags)
                    ) {
                        selectedRecipe = recipe.asSuggestedRecipe
                    }
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.bottom, 8)
        }
    }

    // MARK: - Tap Handlers

    private func openCookedRecipe(_ entry: CookedRecipeEntry) async {
        isLoadingDetail = true
        defer { isLoadingDetail = false }

        if let full = await store.fetchFullRecipe(recipeId: entry.recipeId) {
            selectedRecipe = full
        } else {
            selectedRecipe = SuggestedRecipe(
                name: entry.recipeName,
                cookTime: entry.cookTime,
                matchPercent: 0,
                emojiCover: entry.emojiCover,
                imageUrl: entry.imageUrl,
                tags: []
            )
        }
    }

    // MARK: - States

    private var loadingState: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .tint(Color.phGreen)
            Text("Loading your kitchen...")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "fork.knife.circle")
                .font(.system(size: 48))
                .foregroundStyle(Color.phGreen.opacity(0.5))
            Text("Your kitchen is empty")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)
            Text("Cook or save recipes from the Recipes tab and they'll appear here.")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }
}
