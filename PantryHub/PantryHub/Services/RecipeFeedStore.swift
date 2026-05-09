import SwiftUI
import Supabase

@Observable
final class RecipeFeedStore {
    var isLoading = false
    var error: String?
    var isRefreshingFeedFromSupabase = false
    var feedRefreshMessage: String?

    var selectedMood: Mood = .normal
    var recentlyCooked: [CookedRecipeEntry] = []
    var interactions: [RecipeInteraction] = []
    var savedRecipeNames: Set<String> = []

    private var moodCache: [Mood: [FeedRecipe]] = [:]
    private var _customRecipes: [FeedRecipe] = []
    private var pantryDirty = false
    private var loadingMood: Mood?
    private var sessionLoaded = false
    private var recommendedLoaded = false
    private var loadingRecommended = false
    /// Current in-flight mood-switch task. We cancel this when the user
    /// switches moods so a previous mood's load cannot land in `moodCache`
    /// after the user has already moved on.
    private var currentMoodLoadTask: Task<Void, Never>?

    private var cachedHardBlocks: Set<String> = []
    private var cachedSoftAvoids: Set<String> = []

    var recipes: [FeedRecipe] {
        (moodCache[selectedMood] ?? []) + _customRecipes
    }

    /// Reset all in-memory user state. Call on sign-out so the next user
    /// on the same device cannot see prior recipes or interactions.
    @MainActor
    func clearAll() {
        currentMoodLoadTask?.cancel()
        currentMoodLoadTask = nil
        isLoading = false
        error = nil
        isRefreshingFeedFromSupabase = false
        feedRefreshMessage = nil
        selectedMood = .normal
        recentlyCooked = []
        interactions = []
        savedRecipeNames = []
        moodCache = [:]
        _customRecipes = []
        pantryDirty = false
        loadingMood = nil
        sessionLoaded = false
        recommendedLoaded = false
        loadingRecommended = false
        cachedHardBlocks = []
        cachedSoftAvoids = []
        recommendedRecipes = []
        recommendedCache = [:]
        isLoadingRecommended = false
        cachedPantryItems = []
        swappedSections = []
    }

    private let refreshCountKey = "recipeFeedRefreshCount"
    private let refreshDateKey = "recipeFeedRefreshDate"
    private let feedRefreshedKey = "feedRefreshedDate"

    // MARK: - Global One-Shot Refresh (Supabase only, no Gemini)

    var canFeedRefresh: Bool {
        UserDefaults.standard.string(forKey: feedRefreshedKey) != Self.dateString(for: .now)
    }

    func refreshFeedFromSupabase(userId: String) async -> Bool {
        guard canFeedRefresh, !isRefreshingFeedFromSupabase else { return false }
        isRefreshingFeedFromSupabase = true
        feedRefreshMessage = nil
        defer { isRefreshingFeedFromSupabase = false }

        do {
            let fromDB = try await fetchFromSupabase(userId: userId, mood: selectedMood)
            guard !fromDB.isEmpty else {
                feedRefreshMessage = "No refreshed picks are ready yet."
                return false
            }

            let refreshed = fromDB.sorted { $0.matchPercent > $1.matchPercent }
            moodCache[selectedMood] = refreshed
            UserDefaults.standard.set(Self.dateString(for: .now), forKey: feedRefreshedKey)
            feedRefreshMessage = "Picks refreshed."
            return true
        } catch {
            feedRefreshMessage = "Couldn't refresh picks. Try again."
            return false
        }
    }

    // MARK: - Refresh Counter (global across all moods)

    var refreshCount: Int {
        get {
            checkMidnightReset()
            return UserDefaults.standard.integer(forKey: refreshCountKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: refreshCountKey)
            UserDefaults.standard.set(Self.dateString(for: .now), forKey: refreshDateKey)
        }
    }

    var canRefresh: Bool { refreshCount < 3 }

    private func checkMidnightReset() {
        let storedDate = UserDefaults.standard.string(forKey: refreshDateKey) ?? ""
        let today = Self.dateString(for: .now)
        if storedDate != today {
            UserDefaults.standard.set(0, forKey: refreshCountKey)
            UserDefaults.standard.set(today, forKey: refreshDateKey)
            UserDefaults.standard.removeObject(forKey: feedRefreshedKey)
            moodCache.removeAll()
            recommendedRecipes = []
            recommendedLoaded = false
            recommendedCache.removeAll()
            swappedSections.removeAll()
            for mt in MealType.feedCategories {
                UserDefaults.standard.removeObject(forKey: "sectionRefreshed_\(mt.rawValue)")
            }
            if selectedMood != .normal { selectedMood = .normal }
        }
    }

    // MARK: - Recommended Recipe (dedicated AI generation, mood-dependent)

    /// The single recommended recipe for the currently selected mood.
    var recommendedRecipes: [FeedRecipe] = []

    /// True when recommended section is generating.
    var isLoadingRecommended = false

    /// Per-mood cache so switching moods is instant after first generation.
    private var recommendedCache: [Mood: FeedRecipe] = [:]

    var breakfastRecipes: [FeedRecipe] {
        sectionRecipes(for: .breakfast, count: 1)
    }

    var lunchRecipes: [FeedRecipe] {
        sectionRecipes(for: .lunch, count: 1)
    }

    var dinnerRecipes: [FeedRecipe] {
        sectionRecipes(for: .dinner, count: 1)
    }

    var customRecipes: [FeedRecipe] {
        _customRecipes
    }

    /// True when at least one visible section has content (for page-level empty state).
    var hasAnyVisibleContent: Bool {
        !breakfastRecipes.isEmpty || !lunchRecipes.isEmpty || !dinnerRecipes.isEmpty
    }

    // MARK: - Per-Section Refresh (swap to backup)

    /// Sections that have been swapped to show backup recipe today.
    /// Hydrated from UserDefaults so it persists across app kills.
    var swappedSections: Set<MealType> = {
        var set = Set<MealType>()
        for mt in MealType.feedCategories {
            if UserDefaults.standard.bool(forKey: "sectionRefreshed_\(mt.rawValue)") {
                set.insert(mt)
            }
        }
        return set
    }()

    private let sectionRefreshDateKey = "sectionRefreshDate"

    /// Returns the backup recipe for a meal type (2nd-ranked recipe), or nil if only 1 exists.
    func backupRecipe(for mealType: MealType) -> FeedRecipe? {
        let all = sectionRecipes(for: mealType, count: 2)
        return all.count >= 2 ? all[1] : nil
    }

    /// Whether this section has already used its daily refresh.
    func isSectionRefreshed(_ mealType: MealType) -> Bool {
        checkSectionRefreshReset()
        return UserDefaults.standard.bool(forKey: "sectionRefreshed_\(mealType.rawValue)")
    }

    /// Swap the section to its backup and mark as refreshed for today.
    func swapSection(_ mealType: MealType) {
        swappedSections.insert(mealType)
        UserDefaults.standard.set(true, forKey: "sectionRefreshed_\(mealType.rawValue)")
        UserDefaults.standard.set(Self.dateString(for: .now), forKey: sectionRefreshDateKey)
    }

    /// Resets per-section refresh state at midnight.
    private func checkSectionRefreshReset() {
        let storedDate = UserDefaults.standard.string(forKey: sectionRefreshDateKey) ?? ""
        let today = Self.dateString(for: .now)
        if storedDate != today {
            for mt in MealType.feedCategories {
                UserDefaults.standard.removeObject(forKey: "sectionRefreshed_\(mt.rawValue)")
            }
            UserDefaults.standard.set(today, forKey: sectionRefreshDateKey)
            swappedSections.removeAll()
        }
    }

    // MARK: - Unified Meal-Section Logic (B/L/D/Snacks)

    private func sectionRecipes(for mealType: MealType, count: Int = 1) -> [FeedRecipe] {
        var candidates = recipes
            .filter { $0.mealType == mealType && $0.source == .aiDaily }
            .filter { !RecipeScoringEngine.isHardBlocked(recipe: $0, blockedIngredients: cachedHardBlocks) }

        candidates.sort { lhs, rhs in
            let lhsRank = lhs.sectionRank ?? .max
            let rhsRank = rhs.sectionRank ?? .max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            if lhs.matchPercent != rhs.matchPercent {
                return lhs.matchPercent > rhs.matchPercent
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        // If this section has been swapped, reverse so backup becomes primary
        if swappedSections.contains(mealType) && candidates.count >= 2 {
            candidates.swapAt(0, 1)
        }

        return Array(candidates.prefix(count))
    }

    // MARK: - Mood Filtering

    private func moodFiltered(_ list: [FeedRecipe]) -> [FeedRecipe] {
        let range = selectedMood.cookTimeRange()
        return list.filter { range.contains(parseCookMinutes($0.cookTime)) }
    }

    private func difficultyRank(_ d: String) -> Int {
        switch d.uppercased() {
        case "HARD":   return 3
        case "MEDIUM": return 2
        default:       return 1
        }
    }

    func parseCookMinutes(_ time: String) -> Int {
        let digits = time.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        return Int(digits) ?? 30
    }

    private var cachedPantryItems: [PantryItem] = []

    // MARK: - Pantry Invalidation

    func invalidateCacheForPantryChange() {
        moodCache.removeAll()
        pantryDirty = true
        recommendedLoaded = false
    }

    // MARK: - Load (per-mood, 3-step: memory -> DB -> Gemini)

    func loadFeedForMood(
        mood: Mood? = nil,
        pantryItems: [PantryItem],
        userId: String,
        preferences: UserPreferences = UserPreferences(),
        preferencesStore: UserPreferencesStore? = nil
    ) async {
        let mood = mood ?? selectedMood

        // De-dup: if this exact mood is already loading, don't double-fire.
        // (Different-mood preemption is handled by `switchMood` cancelling the
        // prior task entirely.)
        guard loadingMood != mood else { return }
        loadingMood = mood
        defer { if loadingMood == mood { loadingMood = nil } }

        cachedPantryItems = pantryItems
        error = nil

        if let store = preferencesStore {
            cachedHardBlocks = store.mergedHardBlockIngredients()
            cachedSoftAvoids = store.softAvoidIngredients()
        }

        checkMidnightReset()

        let needsSessionLoad = !sessionLoaded
        if needsSessionLoad { sessionLoaded = true }

        if !needsSessionLoad, let cached = moodCache[mood], !cached.isEmpty, !pantryDirty {
            print("[RecipeFeedStore] Using in-memory cache for mood=\(mood.rawValue) (\(cached.count) recipes)")
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let fromDB: [FeedRecipe]

            if needsSessionLoad {
                async let interactionsTask = RecipeInteractionService.fetchHistory(userId: userId)
                async let cookedTask = RecipeInteractionService.fetchRecentlyCooked(userId: userId)
                async let customTask = fetchCustomRecipes(userId: userId)
                async let moodDbTask = fetchFromSupabase(userId: userId, mood: mood)
                async let savedTask = fetchSavedRecipeNames(userId: userId)

                interactions = await interactionsTask
                recentlyCooked = await cookedTask
                _customRecipes = (try? await customTask) ?? []
                savedRecipeNames = await savedTask
                fromDB = try await moodDbTask
            } else {
                fromDB = try await fetchFromSupabase(userId: userId, mood: mood)
            }

            if !fromDB.isEmpty {
                guard !Task.isCancelled else { return }
                var filtered = filterAllergens(fromDB, allergens: preferences.allergens)
                moodCache[mood] = filtered
                pantryDirty = false
                RecipeImagePreloader.preloadRecipeImages(filtered)
                print("[RecipeFeedStore] Loaded mood=\(mood.rawValue) from Supabase (\(filtered.count) recipes)")
                prewarmOtherMoods(currentMood: mood, userId: userId, allergens: preferences.allergens)
                return
            }

            print("[RecipeFeedStore] No cached recipes for mood=\(mood.rawValue), generating via Gemini...")
            let generationResult = await DailySectionGenerationService.generateDailySectionsResult(
                pantryItems: pantryItems,
                preferences: preferences,
                mood: mood,
                signals: RecommendationSignals(
                    hardBlocks: cachedHardBlocks,
                    softAvoids: cachedSoftAvoids,
                    recentlyCooked: recentlyCooked,
                    savedRecipeNames: savedRecipeNames
                ),
                generationSource: .onDemand
            )
            var generated = generationResult.recipes
            guard !generated.isEmpty else {
                await RecommendationRunAuditService.record(
                    GenerationRunRecord(
                        userId: userId,
                        generatedDate: Self.dateString(for: .now),
                        mood: mood.rawValue,
                        generationType: .sectionBreakfast,
                        source: .onDemand,
                        status: "empty",
                        exactCandidateCount: generationResult.exactCandidateCount,
                        substitutionCandidateCount: generationResult.substitutionCandidateCount,
                        fallbackCandidateCount: generationResult.fallbackCandidateCount,
                        failureReason: "no_section_results"
                    )
                )
                self.error = "Could not generate recipes. Please try again."
                return
            }

            var filtered = filterAllergens(generated, allergens: preferences.allergens)

            // Fetch Pexels images for freshly generated recipes
            let pexelsResults = await PexelsService.fetchImages(for: filtered)
            for i in filtered.indices {
                let id = filtered[i].id
                if let url = pexelsResults[id]?.imageUrl {
                    filtered[i].imageUrl = url
                }
            }

            try await deleteRecipesForMood(userId: userId, mood: mood)
            try await saveToSupabase(filtered, userId: userId, mood: mood)
            await RecommendationRunAuditService.record(
                GenerationRunRecord(
                    userId: userId,
                    generatedDate: Self.dateString(for: .now),
                    mood: mood.rawValue,
                    generationType: .sectionBreakfast,
                    source: .onDemand,
                    status: "success",
                    exactCandidateCount: generationResult.exactCandidateCount,
                    substitutionCandidateCount: generationResult.substitutionCandidateCount,
                    fallbackCandidateCount: generationResult.fallbackCandidateCount,
                    failureReason: nil
                )
            )
            guard !Task.isCancelled else { return }
            moodCache[mood] = filtered
            pantryDirty = false
            RecipeImagePreloader.preloadRecipeImages(filtered)
            print("[RecipeFeedStore] Generated & saved mood=\(mood.rawValue) (\(filtered.count) recipes)")
            prewarmOtherMoods(currentMood: mood, userId: userId, allergens: preferences.allergens)
        } catch {
            self.error = error.localizedDescription
            print("[RecipeFeedStore] Load failed for mood=\(mood.rawValue): \(error)")
        }
    }

    // MARK: - Pre-warm Other Moods

    private func prewarmOtherMoods(currentMood: Mood, userId: String, allergens: [String]) {
        let otherMoods = Mood.allCases.filter { $0 != currentMood && moodCache[$0] == nil }
        guard !otherMoods.isEmpty else { return }

        Task.detached { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: (Mood, [FeedRecipe]).self) { group in
                for mood in otherMoods {
                    group.addTask {
                        let recipes = (try? await self.fetchFromSupabase(userId: userId, mood: mood)) ?? []
                        return (mood, recipes)
                    }
                }
                for await (mood, recipes) in group {
                    if !recipes.isEmpty {
                        let filtered = self.filterAllergens(recipes, allergens: allergens)
                        RecipeImagePreloader.preloadRecipeImages(filtered)
                        await MainActor.run {
                            if self.moodCache[mood] == nil {
                                self.moodCache[mood] = filtered
                                print("[RecipeFeedStore] Pre-warmed mood=\(mood.rawValue) (\(filtered.count) recipes)")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Switch Mood (cache-first, no unnecessary Gemini calls)

    func switchMood(
        _ mood: Mood,
        pantryItems: [PantryItem],
        userId: String,
        preferences: UserPreferences = UserPreferences(),
        preferencesStore: UserPreferencesStore? = nil
    ) async {
        // Cancel any in-flight mood load before kicking the new one. Without
        // this, the previous mood's load would either (a) silently drop the
        // new tap via the same-mood guard, leaving the pill flipped but the
        // feed un-updated, or (b) finish after the user has already moved on
        // and write stale data into another mood's cache.
        currentMoodLoadTask?.cancel()
        // Flip the pill immediately so the UI reflects user intent. The
        // recipes update once the new task completes.
        selectedMood = mood

        let task = Task {
            await self.loadFeedForMood(
                mood: mood,
                pantryItems: pantryItems,
                userId: userId,
                preferences: preferences,
                preferencesStore: preferencesStore
            )
        }
        currentMoodLoadTask = task
        await task.value
    }

    // MARK: - Refresh (scoped to current mood only)

    func refreshFeed(
        pantryItems: [PantryItem],
        userId: String,
        preferences: UserPreferences = UserPreferences()
    ) async {
        let mood = selectedMood
        isLoading = true
        error = nil
        cachedPantryItems = pantryItems
        defer { isLoading = false }

        do {
            try await deleteRecipesForMood(userId: userId, mood: mood)
            moodCache[mood] = nil

            let generationResult = await DailySectionGenerationService.generateDailySectionsResult(
                pantryItems: pantryItems,
                preferences: preferences,
                mood: mood,
                signals: RecommendationSignals(
                    hardBlocks: cachedHardBlocks,
                    softAvoids: cachedSoftAvoids,
                    recentlyCooked: recentlyCooked,
                    savedRecipeNames: savedRecipeNames
                ),
                generationSource: .onDemand
            )
            var generated = generationResult.recipes
            if !generated.isEmpty {
                var filtered = filterAllergens(generated, allergens: preferences.allergens)
                try await saveToSupabase(filtered, userId: userId, mood: mood)
                await RecommendationRunAuditService.record(
                    GenerationRunRecord(
                        userId: userId,
                        generatedDate: Self.dateString(for: .now),
                        mood: mood.rawValue,
                        generationType: .sectionBreakfast,
                        source: .onDemand,
                        status: "success",
                        exactCandidateCount: generationResult.exactCandidateCount,
                        substitutionCandidateCount: generationResult.substitutionCandidateCount,
                        fallbackCandidateCount: generationResult.fallbackCandidateCount,
                        failureReason: nil
                    )
                )
                moodCache[mood] = filtered
                print("[RecipeFeedStore] Refreshed mood=\(mood.rawValue) (\(filtered.count) recipes)")
            }
        } catch {
            self.error = error.localizedDescription
            print("[RecipeFeedStore] Refresh failed for mood=\(mood.rawValue): \(error)")
        }
    }

    // MARK: - Recommended Recipe (dedicated generation, mood-dependent)

    /// Loads 1 recommended recipe for the given mood.
    /// Cache: in-memory → Supabase → AI chain (Gemini+grounding → Gemini plain → OpenAI).
    func loadRecommended(
        mood: Mood,
        pantryItems: [PantryItem],
        userId: String,
        preferences: UserPreferences = UserPreferences()
    ) async {
        guard !loadingRecommended else { return }
        loadingRecommended = true
        defer { loadingRecommended = false }

        cachedPantryItems = pantryItems
        checkMidnightReset()

        // Tier 1: In-memory cache for this mood
        if let cached = recommendedCache[mood] {
            recommendedRecipes = [cached]
            print("[RecipeFeedStore] Recommended: in-memory hit for mood=\(mood.rawValue)")
            return
        }

        isLoadingRecommended = true
        defer { isLoadingRecommended = false }

        // Tier 2: Supabase — check for today's ai_recommended for this mood
        do {
            let fromDB = try await fetchRecommendedFromSupabase(userId: userId, mood: mood)
            if let recipe = fromDB.first {
                recommendedCache[mood] = recipe
                recommendedRecipes = [recipe]
                print("[RecipeFeedStore] Recommended: Supabase hit for mood=\(mood.rawValue)")
                return
            }
        } catch {
            print("[RecipeFeedStore] Recommended: DB fetch failed: \(error)")
        }

        // Tier 3: AI chain — dedicated generation
        guard !pantryItems.isEmpty else {
            recommendedRecipes = []
            return
        }

        do {
            let recentNames = await RecommendedRecipeService.fetchRecentNames(userId: userId)
            let recipe = try await RecommendedRecipeService.generateRecommended(
                mood: mood,
                pantryItems: pantryItems,
                preferences: preferences,
                recentNames: recentNames,
                interactionSummary: RecipeInteractionService.preferenceSummary(from: interactions)
            )

            if var recipe {
                // Fetch Pexels image for the recommended recipe
                let pexelsResult = await PexelsService.fetchImage(
                    query: (recipe.imageSearchQuery?.isEmpty == false) ? recipe.imageSearchQuery! : recipe.name
                )
                if let url = pexelsResult.imageUrl {
                    recipe.imageUrl = url
                }

                // Save to DB and history
                try? await saveRecommendedToSupabase([recipe], userId: userId)
                await RecommendedRecipeService.saveToHistory(
                    userId: userId, recipe: recipe, mood: mood, pantryItems: pantryItems
                )
                await RecommendationRunAuditService.record(
                    GenerationRunRecord(
                        userId: userId,
                        generatedDate: Self.dateString(for: .now),
                        mood: mood.rawValue,
                        generationType: .recommended,
                        source: .onDemand,
                        status: "success",
                        exactCandidateCount: 0,
                        substitutionCandidateCount: 0,
                        fallbackCandidateCount: 0,
                        failureReason: nil
                    )
                )

                recommendedCache[mood] = recipe
                recommendedRecipes = [recipe]
                print("[RecipeFeedStore] Recommended: generated for mood=\(mood.rawValue)")
            } else {
                recommendedRecipes = []
                await RecommendationRunAuditService.record(
                    GenerationRunRecord(
                        userId: userId,
                        generatedDate: Self.dateString(for: .now),
                        mood: mood.rawValue,
                        generationType: .recommended,
                        source: .onDemand,
                        status: "empty",
                        exactCandidateCount: 0,
                        substitutionCandidateCount: 0,
                        fallbackCandidateCount: 0,
                        failureReason: "no_recommendation"
                    )
                )
                error = "Couldn't find a strong recommendation right now. Tap to retry."
            }
        } catch {
            print("[RecipeFeedStore] Recommended: all AI providers failed: \(error)")
            recommendedRecipes = []
            self.error = error.localizedDescription
        }
    }

    func refreshRecommended(
        pantryItems: [PantryItem],
        userId: String,
        preferences: UserPreferences = UserPreferences()
    ) async {
        guard canRefresh else { return }
        refreshCount += 1

        let mood = selectedMood
        recommendedCache[mood] = nil

        // Delete today's recommended for this mood from DB
        try? await deleteRecommendedForMood(userId: userId, mood: mood)

        await loadRecommended(mood: mood, pantryItems: pantryItems, userId: userId, preferences: preferences)
    }

    // MARK: - Recommended Supabase CRUD

    private func fetchRecommendedFromSupabase(userId: String, mood: Mood) async throws -> [FeedRecipe] {
        guard let client = SupabaseService.client else { return [] }
        let todayStr = Self.dateString(for: .now)

        let rows: [RecipeRowWithRelations] = try await client
            .from("recipes")
            .select("*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*)")
            .eq("user_id", value: userId)
            .eq("source", value: "ai_recommended")
            .eq("mood", value: mood.rawValue)
            .eq("generated_date", value: todayStr)
            .execute()
            .value

        return rows.map(Self.mapRowToFeedRecipe)
    }

    private func saveRecommendedToSupabase(_ recipes: [FeedRecipe], userId: String) async throws {
        guard let client = SupabaseService.client else { return }

        for recipe in recipes {
            try await upsertRecipeRecord(
                recipe,
                userId: userId,
                mood: recipe.mood ?? "normal",
                source: .aiRecommended,
                client: client
            )

            try await client.from("recipe_ingredients").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, ing) in recipe.ingredients.enumerated() {
                let ingRow = IngredientInsertRow(
                    recipe_id: recipe.id, name: ing.name,
                    quantity: ing.quantity, sort_order: i,
                    pantry_item_id: ing.pantryItemId,
                    substitution: ing.substitution
                )
                try await client.from("recipe_ingredients").insert(ingRow).execute()
            }

            try await client.from("recipe_steps").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, step) in recipe.steps.enumerated() {
                let stepRow = StepInsertRow(recipe_id: recipe.id, step_number: i + 1, content: step)
                try await client.from("recipe_steps").insert(stepRow).execute()
            }

            try await client.from("recipe_tags").delete().eq("recipe_id", value: recipe.id).execute()
            for tag in recipe.tags {
                let tagRow = TagInsertRow(recipe_id: recipe.id, tag: tag)
                try await client.from("recipe_tags").insert(tagRow).execute()
            }

            try await client.from("recipe_substitutions").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, sub) in recipe.substitutions.enumerated() {
                let subRow = SubInsertRow(recipe_id: recipe.id, substitution: sub, sort_order: i)
                try await client.from("recipe_substitutions").insert(subRow).execute()
            }
        }
    }

    private func deleteRecommendedForMood(userId: String, mood: Mood) async throws {
        guard let client = SupabaseService.client else { return }
        let todayStr = Self.dateString(for: .now)

        // Protect saved recipes from deletion
        let savedRows: [SavedRecipeIdRow] = (try? await client
            .from("user_saved_recipes")
            .select("recipe_id")
            .eq("user_id", value: userId)
            .eq("is_deleted", value: false)
            .execute()
            .value) ?? []
        let savedIds = Set(savedRows.map(\.recipe_id))

        let candidates: [RecipeIdRow] = try await client
            .from("recipes")
            .select("id")
            .eq("user_id", value: userId)
            .eq("source", value: "ai_recommended")
            .eq("mood", value: mood.rawValue)
            .eq("generated_date", value: todayStr)
            .execute()
            .value

        for candidate in candidates where !savedIds.contains(candidate.id) {
            try await client
                .from("recipes")
                .delete()
                .eq("id", value: candidate.id)
                .execute()
        }
    }

    // MARK: - Custom Recipes

    func addCustomRecipe(_ recipe: FeedRecipe, userId: String) async {
        var r = recipe
        r.source = .custom
        r.generatedDate = .now

        do {
            try await saveToSupabase([r], userId: userId, mood: .normal)
            _customRecipes.append(r)
        } catch {
            print("[RecipeFeedStore] Save custom failed: \(error)")
        }
    }

    // MARK: - Allergen Hard-Block

    private func filterAllergens(_ recipes: [FeedRecipe], allergens: [String]) -> [FeedRecipe] {
        guard !allergens.isEmpty else { return recipes }
        return recipes.filter { recipe in
            let ingredientNames = recipe.ingredients.map { $0.name.lowercased() }
            let recipeName = recipe.name.lowercased()
            let allText = ingredientNames + [recipeName]
            return !allergens.contains { allergen in
                let lower = allergen.lowercased()
                return allText.contains { $0.contains(lower) }
            }
        }
    }

    /// Recomputes matchPercent from actual pantry linking. Only overwrites when
    /// pantry is available (count > 0) to avoid zeroing out during cold start.
    private func recomputeMatchPercents(_ recipes: inout [FeedRecipe]) {
        guard !cachedPantryItems.isEmpty else { return }
        for i in recipes.indices {
            let real = RecipeScoringEngine.trueMatchPercent(recipe: recipes[i], pantryItems: cachedPantryItems)
            recipes[i].matchPercent = Int(real)
        }
    }

    // MARK: - Supabase CRUD

    private func fetchFromSupabase(userId: String, mood: Mood) async throws -> [FeedRecipe] {
        guard let client = SupabaseService.client else { return [] }
        let todayStr = Self.dateString(for: .now)

        let rows: [RecipeRowWithRelations] = try await client
            .from("recipes")
            .select("*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*)")
            .eq("user_id", value: userId)
            .eq("source", value: "ai_daily")
            .eq("mood", value: mood.rawValue)
            .eq("generated_date", value: todayStr)
            .execute()
            .value

        return rows.map(Self.mapRowToFeedRecipe)
    }

    private func fetchCustomRecipes(userId: String) async throws -> [FeedRecipe] {
        guard let client = SupabaseService.client else { return [] }

        let rows: [RecipeRowWithRelations] = try await client
            .from("recipes")
            .select("*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*)")
            .eq("user_id", value: userId)
            .eq("source", value: "custom")
            .execute()
            .value

        return rows.map(Self.mapRowToFeedRecipe)
    }

    private static func mapRowToFeedRecipe(_ row: RecipeRowWithRelations) -> FeedRecipe {
        let ingredients = row.recipe_ingredients
            .sorted { ($0.sort_order ?? 0) < ($1.sort_order ?? 0) }
            .map { RecipeIngredient(id: $0.id, name: $0.name, quantity: $0.quantity ?? "", pantryItemId: $0.pantry_item_id, substitution: $0.substitution) }

        let steps = row.recipe_steps
            .sorted { $0.step_number < $1.step_number }
            .map(\.content)

        let tags = row.recipe_tags.map(\.tag)

        let substitutions = row.recipe_substitutions
            .sorted { ($0.sort_order ?? 0) < ($1.sort_order ?? 0) }
            .map(\.substitution)

        return FeedRecipe(
            id: row.id,
            name: row.name,
            cookTime: row.cook_time ?? "30 min",
            matchPercent: row.match_percent ?? 85,
            emojiCover: row.emoji_cover ?? "🍳",
            imageUrl: row.image_url,
            imageValidated: row.image_validated ?? false,
            photographerName: row.photographer_name,
            photographerUrl: row.photographer_url,
            mealType: MealType(rawValue: row.meal_type ?? "Dinner") ?? .dinner,
            source: RecipeSource(rawValue: row.source ?? "ai_daily") ?? .aiDaily,
            generatedDate: parseDate(row.generated_date) ?? .now,
            description: row.description ?? "",
            difficulty: row.difficulty ?? "EASY",
            ingredients: ingredients,
            steps: steps,
            substitutions: substitutions,
            tags: tags,
            mood: row.mood,
            sectionRank: row.section_rank,
            generationType: row.generation_type.flatMap(RecommendationGenerationType.init(rawValue:)),
            confidenceTier: row.confidence_tier.flatMap(RecommendationConfidenceTier.init(rawValue:)) ?? .exact,
            missingIngredientCount: row.missing_ingredient_count ?? 0,
            missingIngredientsSummary: row.missing_ingredients_summary,
            approvedSubstitutionsSummary: row.approved_substitutions_summary,
            generationSource: row.generation_source.flatMap(RecommendationGenerationSource.init(rawValue:)),
            generationVersion: row.generation_version ?? 1
        )
    }

    private func saveToSupabase(_ recipes: [FeedRecipe], userId: String, mood: Mood) async throws {
        guard let client = SupabaseService.client else { return }

        for recipe in recipes {
            try await upsertRecipeRecord(
                recipe,
                userId: userId,
                mood: mood.rawValue,
                source: recipe.source,
                client: client
            )

            try await client.from("recipe_ingredients").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, ing) in recipe.ingredients.enumerated() {
                let ingRow = IngredientInsertRow(
                    recipe_id: recipe.id, name: ing.name,
                    quantity: ing.quantity, sort_order: i,
                    pantry_item_id: ing.pantryItemId,
                    substitution: ing.substitution
                )
                try await client.from("recipe_ingredients").insert(ingRow).execute()
            }

            try await client.from("recipe_steps").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, step) in recipe.steps.enumerated() {
                let stepRow = StepInsertRow(recipe_id: recipe.id, step_number: i + 1, content: step)
                try await client.from("recipe_steps").insert(stepRow).execute()
            }

            try await client.from("recipe_tags").delete().eq("recipe_id", value: recipe.id).execute()
            for tag in recipe.tags {
                let tagRow = TagInsertRow(recipe_id: recipe.id, tag: tag)
                try await client.from("recipe_tags").insert(tagRow).execute()
            }

            try await client.from("recipe_substitutions").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, sub) in recipe.substitutions.enumerated() {
                let subRow = SubInsertRow(recipe_id: recipe.id, substitution: sub, sort_order: i)
                try await client.from("recipe_substitutions").insert(subRow).execute()
            }
        }
    }

    private func upsertRecipeRecord(
        _ recipe: FeedRecipe,
        userId: String,
        mood: String,
        source: RecipeSource,
        client: SupabaseClient
    ) async throws {
        let row = RecipeInsertRow(
            id: recipe.id,
            user_id: userId,
            name: recipe.name,
            cook_time: recipe.cookTime,
            servings: 2,
            emoji_cover: recipe.emojiCover,
            match_percent: recipe.matchPercent,
            image_url: recipe.imageUrl,
            image_validated: recipe.imageValidated,
            photographer_name: recipe.photographerName,
            photographer_url: recipe.photographerUrl,
            meal_type: recipe.mealType.rawValue,
            source: source.rawValue,
            generated_date: Self.dateString(for: recipe.generatedDate),
            description: recipe.description,
            difficulty: recipe.difficulty,
            mood: mood,
            generation_type: recipe.generationType?.rawValue ?? generationTypeFallback(for: source, mealType: recipe.mealType).rawValue,
            confidence_tier: recipe.confidenceTier.rawValue,
            missing_ingredient_count: recipe.missingIngredientCount,
            missing_ingredients_summary: recipe.missingIngredientsSummary,
            approved_substitutions_summary: recipe.approvedSubstitutionsSummary,
            generation_source: recipe.generationSource?.rawValue,
            generation_version: recipe.generationVersion,
            section_rank: recipe.sectionRank
        )

        do {
            try await client.from("recipes").upsert(row, onConflict: "id").execute()
        } catch {
            let legacy = LegacyRecipeInsertRow(
                id: recipe.id,
                user_id: userId,
                name: recipe.name,
                cook_time: recipe.cookTime,
                servings: 2,
                emoji_cover: recipe.emojiCover,
                match_percent: recipe.matchPercent,
                image_url: recipe.imageUrl,
                image_validated: recipe.imageValidated,
                photographer_name: recipe.photographerName,
                photographer_url: recipe.photographerUrl,
                meal_type: recipe.mealType.rawValue,
                source: source.rawValue,
                generated_date: Self.dateString(for: recipe.generatedDate),
                description: recipe.description,
                difficulty: recipe.difficulty,
                mood: mood
            )
            try await client.from("recipes").upsert(legacy, onConflict: "id").execute()
        }
    }

    private func generationTypeFallback(for source: RecipeSource, mealType: MealType) -> RecommendationGenerationType {
        if source == .aiRecommended {
            return .recommended
        }
        switch mealType {
        case .breakfast: return .sectionBreakfast
        case .lunch: return .sectionLunch
        case .dinner, .snacks, .other: return .sectionDinner
        }
    }

    private func deleteRecipesForMood(userId: String, mood: Mood) async throws {
        guard let client = SupabaseService.client else { return }
        let todayStr = Self.dateString(for: .now)

        let savedRows: [SavedRecipeIdRow] = (try? await client
            .from("user_saved_recipes")
            .select("recipe_id")
            .eq("user_id", value: userId)
            .eq("is_deleted", value: false)
            .execute()
            .value) ?? []
        let savedIds = Set(savedRows.map(\.recipe_id))

        if savedIds.isEmpty {
            try await client
                .from("recipes")
                .delete()
                .eq("user_id", value: userId)
                .eq("source", value: "ai_daily")
                .eq("mood", value: mood.rawValue)
                .eq("generated_date", value: todayStr)
                .execute()
            return
        }

        let candidates: [RecipeIdRow] = try await client
            .from("recipes")
            .select("id")
            .eq("user_id", value: userId)
            .eq("source", value: "ai_daily")
            .eq("mood", value: mood.rawValue)
            .eq("generated_date", value: todayStr)
            .execute()
            .value

        for candidate in candidates {
            if savedIds.contains(candidate.id) {
                try? await RecipeInteractionService.makeRecipePermanent(recipeId: candidate.id)
                print("[RecipeFeedStore] Protected saved recipe \(candidate.id) from deletion")
            } else {
                try await client
                    .from("recipes")
                    .delete()
                    .eq("id", value: candidate.id)
                    .execute()
            }
        }
    }

    // MARK: - Saved Recipe Names (name-based matching across daily regenerations)

    private func fetchSavedRecipeNames(userId: String) async -> Set<String> {
        guard let client = SupabaseService.client else { return [] }
        do {
            let rows: [SavedRecipeNameRow] = try await client
                .from("user_saved_recipes")
                .select("recipe_id, recipes(name)")
                .eq("user_id", value: userId)
                .eq("is_deleted", value: false)
                .execute()
                .value
            return Set(rows.compactMap { $0.recipes?.name.lowercased() })
        } catch {
            print("[RecipeFeedStore] Fetch saved names failed: \(error)")
            return []
        }
    }

    // MARK: - Date Helpers

    static func dateString(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.string(from: date)
    }

    static func parseDate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.date(from: string)
    }
}

// MARK: - Supabase DTOs

private struct RecipeRowWithRelations: Codable {
    let id: UUID
    let user_id: String
    let name: String
    let cook_time: String?
    let servings: Int?
    let emoji_cover: String?
    let match_percent: Int?
    let image_url: String?
    let image_validated: Bool?
    let photographer_name: String?
    let photographer_url: String?
    let meal_type: String?
    let source: String?
    let generated_date: String?
    let description: String?
    let difficulty: String?
    let mood: String?
    let generation_type: String?
    let confidence_tier: String?
    let missing_ingredient_count: Int?
    let missing_ingredients_summary: String?
    let approved_substitutions_summary: String?
    let generation_source: String?
    let generation_version: Int?
    let section_rank: Int?
    let recipe_ingredients: [IngredientRow]
    let recipe_steps: [StepRow]
    let recipe_tags: [TagRow]
    let recipe_substitutions: [SubstitutionRow]
}

private struct RecipeInsertRow: Codable {
    let id: UUID
    let user_id: String
    let name: String
    let cook_time: String
    let servings: Int
    let emoji_cover: String
    let match_percent: Int
    let image_url: String?
    let image_validated: Bool
    let photographer_name: String?
    let photographer_url: String?
    let meal_type: String
    let source: String
    let generated_date: String
    let description: String
    let difficulty: String
    let mood: String
    let generation_type: String
    let confidence_tier: String
    let missing_ingredient_count: Int
    let missing_ingredients_summary: String?
    let approved_substitutions_summary: String?
    let generation_source: String?
    let generation_version: Int
    let section_rank: Int?
}

private struct LegacyRecipeInsertRow: Codable {
    let id: UUID
    let user_id: String
    let name: String
    let cook_time: String
    let servings: Int
    let emoji_cover: String
    let match_percent: Int
    let image_url: String?
    let image_validated: Bool
    let photographer_name: String?
    let photographer_url: String?
    let meal_type: String
    let source: String
    let generated_date: String
    let description: String
    let difficulty: String
    let mood: String
}

private struct IngredientRow: Codable {
    let id: UUID
    let name: String
    let quantity: String?
    let pantry_item_id: UUID?
    let sort_order: Int?
    let substitution: String?
}

private struct IngredientInsertRow: Codable {
    let recipe_id: UUID
    let name: String
    let quantity: String
    let sort_order: Int
    let pantry_item_id: UUID?
    let substitution: String?
}

private struct StepRow: Codable {
    let id: UUID
    let step_number: Int
    let content: String
}

private struct StepInsertRow: Codable {
    let recipe_id: UUID
    let step_number: Int
    let content: String
}

private struct TagRow: Codable {
    let recipe_id: UUID
    let tag: String
}

private struct TagInsertRow: Codable {
    let recipe_id: UUID
    let tag: String
}

private struct SubstitutionRow: Codable {
    let id: UUID
    let substitution: String
    let sort_order: Int?
}

private struct SubInsertRow: Codable {
    let recipe_id: UUID
    let substitution: String
    let sort_order: Int
}

private struct SavedRecipeIdRow: Codable {
    let recipe_id: UUID
}

private struct RecipeIdRow: Codable {
    let id: UUID
}

private struct SavedRecipeNameRow: Codable {
    let recipe_id: UUID
    let recipes: SavedRecipeJoinedName?
}

private struct SavedRecipeJoinedName: Codable {
    let name: String
}
