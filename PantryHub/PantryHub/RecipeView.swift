import SwiftUI

struct RecipeView: View {
    @Environment(PantryStore.self) var pantryStore
    @Environment(RecipeFeedStore.self) var feedStore
    @Environment(AuthService.self) var authService
    @Environment(UserPreferencesStore.self) var preferencesStore
    @Environment(SavedRecipeStore.self) var savedRecipeStore
    @State private var selectedRecipe: SuggestedRecipe? = nil
    @State private var showChat = false
    @State private var selectedMealTab: MealType = {
        let h = Calendar.current.component(.hour, from: .now)
        if (6...10).contains(h)  { return .breakfast }
        if (11...14).contains(h) { return .lunch }
        return .dinner
    }()

    var body: some View {
        ZStack {
            Color.phWarmCream.ignoresSafeArea()

            if feedStore.isLoading && feedStore.recipes.isEmpty {
                loadingState
            } else if pantryStore.items.isEmpty {
                emptyPantryState
            } else if feedStore.recipes.isEmpty {
                emptyFeedState
            } else {
                whiteCardContent
            }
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
        .fullScreenCover(isPresented: $showChat) {
            RecipeChatView()
                .environment(pantryStore)
                .environment(savedRecipeStore)
                .environment(feedStore)
                .environment(authService)
                .environment(preferencesStore)
        }
        .task(id: feedStore.selectedMood) {
            await loadFeed()
        }
        .onChange(of: pantryStore.revision) { _, _ in
            feedStore.invalidateCacheForPantryChange()
            Task { await loadFeed() }
        }
    }

    private func loadFeed() async {
        guard let userId = authService.currentUserId else { return }
        await preferencesStore.load(userId: userId)
        await feedStore.loadFeedForMood(
            mood: feedStore.selectedMood,
            pantryItems: pantryStore.items,
            userId: userId,
            preferences: preferencesStore.preferences,
            preferencesStore: preferencesStore
        )
    }

    // MARK: - White Card Content

    private var whiteCardContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                whiteCardSurface
            }
        }
        .clipped()
    }

    private var whiteCardSurface: some View {
        VStack(spacing: 16) {
            moodSection
            if feedStore.hasAnyVisibleContent {
                refreshButton
                mealTabSelector
                activeTabContent
            } else {
                allSectionsEmptyState
            }
            Color.clear.frame(height: 8)
        }
        .padding(.top, 4)
        .background(
            Color.phCard
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
        )
    }

    // MARK: - Section 0: Mood Selector

    @ViewBuilder
    private var moodSection: some View {
        MoodSelectorView(
            selectedMood: feedStore.selectedMood,
            onSelect: { newMood in
                Task {
                    guard let userId = authService.currentUserId else { return }
                    await feedStore.switchMood(
                        newMood,
                        pantryItems: pantryStore.items,
                        userId: userId,
                        preferences: preferencesStore.preferences,
                        preferencesStore: preferencesStore
                    )
                }
            }
        )
    }

    // MARK: - Refresh Button

    private var refreshButton: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Spacer()
                if feedStore.canFeedRefresh {
                    Button {
                        Task {
                            guard let userId = authService.currentUserId else { return }
                            _ = await feedStore.refreshFeedFromSupabase(userId: userId)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .semibold))
                            Text(feedStore.isRefreshingFeedFromSupabase ? "Refreshing..." : "Refresh picks")
                                .font(.phCaptionMed)
                        }
                        .foregroundStyle(Color.phGreen)
                    }
                    .buttonStyle(.plain)
                    .disabled(feedStore.isRefreshingFeedFromSupabase)
                } else {
                    Text("Picks refreshed today")
                        .font(.phCaption)
                        .foregroundStyle(Color.phTextHint)
                }
            }
            if let message = feedStore.feedRefreshMessage {
                Text(message)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextHint)
            }
        }
        .padding(.horizontal, Theme.padding)
    }

    // MARK: - Meal Tab Selector

    private var mealTabSelector: some View {
        HStack(spacing: 8) {
            ForEach(MealType.feedCategories, id: \.self) { tab in
                Button { selectedMealTab = tab } label: {
                    Text(tab.tabLabel)
                        .font(.phCaptionMed)
                        .foregroundStyle(selectedMealTab == tab ? .white : Color.phTextPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(selectedMealTab == tab ? Color.phGreen : Color.clear)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().strokeBorder(
                                selectedMealTab == tab ? Color.clear : Color.phBorder,
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, Theme.padding)
    }

    // MARK: - Active Tab Content

    @ViewBuilder
    private var activeTabContent: some View {
        let recipes: [FeedRecipe] = {
            switch selectedMealTab {
            case .breakfast: return feedStore.breakfastRecipes
            case .lunch:     return feedStore.lunchRecipes
            default:         return feedStore.dinnerRecipes
            }
        }()

        if let recipe = recipes.first {
            let expiry = RecipeScoringEngine.expiryIndicator(
                recipe: recipe,
                pantryItems: pantryStore.items
            )
            RecipeSectionCardView(
                recipe: recipe,
                showExpiryWarning: expiry.show,
                expiryText: expiry.text
            ) {
                logTap(recipe)
                selectedRecipe = recipe.asSuggestedRecipe
            }
            .padding(.horizontal, Theme.padding)
            .padding(.bottom, 8)
        } else if feedStore.error != nil {
            // AI / network actually failed. Tell the user that — and offer Retry,
            // not "Ask the Chef" (which would just hit the same broken path).
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.icloud")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.phOrange)
                Text("We couldn't load \(selectedMealTab.tabLabel) recipes right now.")
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await loadFeed() }
                } label: {
                    Text("Try again")
                        .font(.phCaptionMed)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(Color.phGreen)
                        .cornerRadius(Theme.chipCorner)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 20)
        } else {
            // AI succeeded but found nothing matching the pantry for this meal.
            VStack(spacing: 8) {
                Text("Nothing in your pantry matched a \(selectedMealTab.tabLabel.lowercased()) recipe today.")
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
                    .multilineTextAlignment(.center)
                Button { showChat = true } label: {
                    Text("Ask the Chef →")
                        .font(.phCaptionMed)
                        .foregroundStyle(Color.phGreen)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 20)
        }
    }

    // MARK: - Interaction Logging

    private func logTap(_ recipe: FeedRecipe) {
        guard let userId = authService.currentUserId else { return }
        Task {
            await RecipeInteractionService.logTap(
                userId: userId,
                recipeId: recipe.id,
                recipeName: recipe.name
            )
        }
    }

    // MARK: - States

    private var loadingState: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .tint(Color.phGreen)
            Text("Generating recipes from your pantry...")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyPantryState: some View {
        VStack(spacing: 16) {
            Image(systemName: "refrigerator")
                .font(.system(size: 48))
                .foregroundStyle(Color.phGreen.opacity(0.5))
            Text("Add items to your pantry first")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)
            Text("Once you have ingredients, we'll generate personalized recipes for you.")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFeedState: some View {
        VStack(spacing: 16) {
            Image(systemName: "fork.knife.circle")
                .font(.system(size: 48))
                .foregroundStyle(Color.phGreen.opacity(0.5))
            if let err = feedStore.error {
                Text(err)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextSecond)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            Button {
                Task { await loadFeed() }
            } label: {
                Text("Generate Recipes")
                    .font(.phBodyMed)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.chipCorner)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var allSectionsEmptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.badge.xmark")
                .font(.system(size: 36))
                .foregroundStyle(Color.phGreen.opacity(0.4))
            Text("No recipes match your current mood, pantry, and preferences.")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
            Text("Try changing the mood tab or updating your pantry.")
                .font(.phCaption)
                .foregroundStyle(Color.phTextHint)
                .multilineTextAlignment(.center)
            Button {
                Task { await loadFeed() }
            } label: {
                Text("Regenerate Recipes")
                    .font(.phCaptionMed)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.chipCorner)
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
    }
}

#Preview {
    NavigationStack {
        RecipeView()
            .environment(PantryStore.preview())
            .environment(RecipeFeedStore())
            .environment(AuthService())
            .environment(UserPreferencesStore())
    }
}
