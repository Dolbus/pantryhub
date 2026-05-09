//
//  BackgroundRecommendationTask.swift
//  PantryHub
//
//  Handles BGAppRefreshTask to pre-generate recommended recipes at midnight
//  so they're ready when the user opens the app in the morning.
//

import BackgroundTasks
import Foundation
import Supabase

enum BackgroundRecommendationTask {

    static let taskIdentifier = "com.pantryhub.recommendation.refresh"
    private static let generationEnabled = false

    // MARK: - Registration

    /// Call from PantryHubApp.init() to register the task handler.
    static func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            // BGTask closure is @Sendable and runs off MainActor — dispatch back
            Task { @MainActor in
                guard let refreshTask = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                Self.handleRefresh(refreshTask)
            }
        }
        print("[BGTask] Registered \(taskIdentifier)")
    }

    // MARK: - Scheduling

    /// Schedules the next midnight refresh. Call when the app goes to background.
    static func scheduleNextRefresh() {
        guard generationEnabled else {
            print("[BGTask] Background recipe generation disabled until preferences are supported")
            return
        }

        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = nextMidnight()

        do {
            try BGTaskScheduler.shared.submit(request)
            print("[BGTask] Scheduled refresh for \(request.earliestBeginDate?.description ?? "nil")")
        } catch {
            print("[BGTask] Failed to schedule: \(error.localizedDescription)")
        }
    }

    // MARK: - Task Handler

    private static func handleRefresh(_ task: BGAppRefreshTask) {
        guard generationEnabled else {
            print("[BGTask] Background recipe generation disabled until preferences are supported")
            task.setTaskCompleted(success: true)
            return
        }

        // Schedule the next one immediately so we don't lose the chain
        scheduleNextRefresh()

        // Early exit: no authenticated user — don't waste the 30s budget
        guard let userId = AuthService.persistedUserId() else {
            print("[BGTask] No authenticated user — skipping")
            task.setTaskCompleted(success: false)
            return
        }

        // Prevent double-calling setTaskCompleted (would crash)
        var didComplete = false
        func completeOnce(success: Bool) {
            guard !didComplete else { return }
            didComplete = true
            task.setTaskCompleted(success: success)
            print("[BGTask] Completed (success: \(success))")
        }

        // If iOS cancels us, complete with failure
        task.expirationHandler = {
            completeOnce(success: false)
        }

        Task {
            do {
                try await generateForAllMoods(userId: userId)
                completeOnce(success: true)
            } catch {
                print("[BGTask] generateForAllMoods threw: \(error)")
                completeOnce(success: false)
            }
        }
    }

    // MARK: - Generation

    private static func generateForAllMoods(userId: String) async throws {
        // Fetch pantry items
        guard let client = SupabaseService.client else {
            print("[BGTask] No Supabase client — skipping")
            return
        }

        let pantryItems: [PantryItem]
        do {
            pantryItems = try await fetchPantryItems(client: client, userId: userId)
        } catch {
            print("[BGTask] Failed to fetch pantry: \(error)")
            return
        }

        guard !pantryItems.isEmpty else {
            print("[BGTask] Empty pantry — skipping")
            return
        }

        // Load user preferences
        let preferences = fetchPreferences(userId: userId)

        // Fetch 30-day history once (shared across moods)
        let recentNames = await RecommendedRecipeService.fetchRecentNames(userId: userId)

        // Generate for all 3 moods: daily feed (6 recipes) + recommended (1 recipe)
        for mood in Mood.allCases {
            guard !Task.isCancelled else { break }

            // 1. Daily feed: 6 recipes (2 Breakfast, 2 Lunch, 2 Dinner)
            do {
                let generationResult = await DailySectionGenerationService.generateDailySectionsResult(
                    pantryItems: pantryItems,
                    preferences: preferences,
                    mood: mood,
                    generationSource: .iosBackgroundRefresh
                )
                var recipes = generationResult.recipes
                for index in recipes.indices {
                    recipes[index].generationSource = .iosBackgroundRefresh
                    recipes[index].generationVersion = DailySectionGenerationService.generationVersion
                }
                if !recipes.isEmpty {
                    try? await saveDailyRecipesToSupabase(recipes, userId: userId, mood: mood, client: client)
                    await RecommendationRunAuditService.record(
                        GenerationRunRecord(
                            userId: userId,
                            generatedDate: RecipeFeedStore.dateString(for: .now),
                            mood: mood.rawValue,
                            generationType: .sectionBreakfast,
                            source: .iosBackgroundRefresh,
                            status: "success",
                            exactCandidateCount: generationResult.exactCandidateCount,
                            substitutionCandidateCount: generationResult.substitutionCandidateCount,
                            fallbackCandidateCount: generationResult.fallbackCandidateCount,
                            failureReason: nil
                        )
                    )
                    print("[BGTask] Daily feed: \(recipes.count) recipes for mood=\(mood.rawValue)")
                } else {
                    await RecommendationRunAuditService.record(
                        GenerationRunRecord(
                            userId: userId,
                            generatedDate: RecipeFeedStore.dateString(for: .now),
                            mood: mood.rawValue,
                            generationType: .sectionBreakfast,
                            source: .iosBackgroundRefresh,
                            status: "empty",
                            exactCandidateCount: generationResult.exactCandidateCount,
                            substitutionCandidateCount: generationResult.substitutionCandidateCount,
                            fallbackCandidateCount: generationResult.fallbackCandidateCount,
                            failureReason: "no_section_results"
                        )
                    )
                }
            } catch {
                print("[BGTask] Daily feed failed for mood=\(mood.rawValue): \(error)")
            }

            // 2. Recommended recipe: 1 per mood
            do {
                var recipe = try await RecommendedRecipeService.generateRecommended(
                    mood: mood,
                    pantryItems: pantryItems,
                    preferences: preferences,
                    recentNames: recentNames,
                    interactionSummary: ""
                )

                if var recipe {
                    recipe.generationSource = .iosBackgroundRefresh
                    recipe.generationVersion = RecommendedRecipeGenerationService.generationVersion
                    try? await saveRecipeToSupabase(recipe, userId: userId, client: client)
                    await RecommendedRecipeService.saveToHistory(
                        userId: userId, recipe: recipe, mood: mood, pantryItems: pantryItems
                    )
                    await RecommendationRunAuditService.record(
                        GenerationRunRecord(
                            userId: userId,
                            generatedDate: RecipeFeedStore.dateString(for: .now),
                            mood: mood.rawValue,
                            generationType: .recommended,
                            source: .iosBackgroundRefresh,
                            status: "success",
                            exactCandidateCount: 0,
                            substitutionCandidateCount: 0,
                            fallbackCandidateCount: 0,
                            failureReason: nil
                        )
                    )
                    print("[BGTask] Recommended for mood=\(mood.rawValue): \(recipe.name)")
                }
            } catch {
                print("[BGTask] Recommended failed for mood=\(mood.rawValue): \(error)")
            }
        }
    }

    // MARK: - Helpers

    private static func nextMidnight() -> Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
        return calendar.startOfDay(for: tomorrow)
    }

    private static func fetchPantryItems(client: SupabaseClient, userId: String) async throws -> [PantryItem] {
        struct UnitRow: Codable {
            let id: UUID
            let fullness: Double
            let is_opened: Bool
            let sort_order: Int
        }
        struct ProductRow: Codable {
            let id: UUID
            let name: String
            let brand: String
            let category: String
            let location: String
            let expiry_date: Date?
            let emoji_representation: String
            let silhouette_symbol: String
            let image_url: String?
            let pantry_units: [UnitRow]
        }

        let rows: [ProductRow] = try await client
            .from("products")
            .select("*, pantry_units(*)")
            .eq("user_id", value: userId)
            .execute()
            .value

        return rows.compactMap { row in
            let units = row.pantry_units
                .sorted { $0.sort_order < $1.sort_order }
                .map { PantryUnit(id: $0.id, fullness: $0.fullness, isOpened: $0.is_opened) }
            guard !units.isEmpty else { return nil }
            return PantryItem(
                id: row.id,
                name: row.name,
                brand: row.brand,
                category: ItemCategory(rawValue: row.category) ?? .produce,
                location: PantryLocation(rawValue: row.location) ?? .unassigned,
                units: units,
                expiryDate: row.expiry_date,
                emojiRepresentation: row.emoji_representation,
                silhouetteSymbol: row.silhouette_symbol,
                imageUrl: row.image_url
            )
        }
    }

    private static func fetchPreferences(userId: String) -> UserPreferences {
        // UserPreferencesStore is @MainActor, but we just need a fresh instance
        // In background context, return defaults — foreground will have full prefs
        return UserPreferences()
    }

    private static func saveRecipeToSupabase(_ recipe: FeedRecipe, userId: String, client: SupabaseClient) async throws {
        let dateStr = RecipeFeedStore.dateString(for: recipe.generatedDate)

        struct RecipeBGInsertRow: Codable {
            let id: UUID
            let user_id: String
            let name: String
            let cook_time: String
            let servings: Int
            let emoji_cover: String
            let match_percent: Int
            let image_url: String?
            let photographer_name: String?
            let photographer_url: String?
            let meal_type: String
            let source: String
            let generated_date: String
            let description: String
            let difficulty: String
            let mood: String?
            let generation_type: String
            let confidence_tier: String
            let missing_ingredient_count: Int
            let missing_ingredients_summary: String?
            let approved_substitutions_summary: String?
            let generation_source: String?
            let generation_version: Int
            let section_rank: Int?
        }

        struct LegacyRecipeBGInsertRow: Codable {
            let id: UUID
            let user_id: String
            let name: String
            let cook_time: String
            let servings: Int
            let emoji_cover: String
            let match_percent: Int
            let image_url: String?
            let photographer_name: String?
            let photographer_url: String?
            let meal_type: String
            let source: String
            let generated_date: String
            let description: String
            let difficulty: String
            let mood: String?
        }

        let row = RecipeBGInsertRow(
            id: recipe.id,
            user_id: userId,
            name: recipe.name,
            cook_time: recipe.cookTime,
            servings: 2,
            emoji_cover: recipe.emojiCover,
            match_percent: recipe.matchPercent,
            image_url: recipe.imageUrl,
            photographer_name: recipe.photographerName,
            photographer_url: recipe.photographerUrl,
            meal_type: recipe.mealType.rawValue,
            source: RecipeSource.aiRecommended.rawValue,
            generated_date: dateStr,
            description: recipe.description,
            difficulty: recipe.difficulty,
            mood: recipe.mood,
            generation_type: recipe.generationType?.rawValue ?? RecommendationGenerationType.recommended.rawValue,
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
            let legacy = LegacyRecipeBGInsertRow(
                id: recipe.id,
                user_id: userId,
                name: recipe.name,
                cook_time: recipe.cookTime,
                servings: 2,
                emoji_cover: recipe.emojiCover,
                match_percent: recipe.matchPercent,
                image_url: recipe.imageUrl,
                photographer_name: recipe.photographerName,
                photographer_url: recipe.photographerUrl,
                meal_type: recipe.mealType.rawValue,
                source: RecipeSource.aiRecommended.rawValue,
                generated_date: dateStr,
                description: recipe.description,
                difficulty: recipe.difficulty,
                mood: recipe.mood
            )
            try await client.from("recipes").upsert(legacy, onConflict: "id").execute()
        }

        // Save ingredients
        for ingredient in recipe.ingredients {
            struct IngredientRow: Codable {
                let recipe_id: UUID
                let name: String
                let quantity: String
                let pantry_item_id: UUID?
                let substitution: String?
            }
            let ingRow = IngredientRow(
                recipe_id: recipe.id,
                name: ingredient.name,
                quantity: ingredient.quantity,
                pantry_item_id: ingredient.pantryItemId,
                substitution: ingredient.substitution
            )
            try? await client.from("recipe_ingredients").insert(ingRow).execute()
        }

        // Save steps
        for (idx, step) in recipe.steps.enumerated() {
            struct StepRow: Codable {
                let recipe_id: UUID
                let step_number: Int
                let content: String
            }
            let stepRow = StepRow(recipe_id: recipe.id, step_number: idx + 1, content: step)
            try? await client.from("recipe_steps").insert(stepRow).execute()
        }
    }

    /// Saves daily feed recipes (6 per mood: 2B, 2L, 2D) to Supabase for foreground cache hit.
    private static func saveDailyRecipesToSupabase(_ recipes: [FeedRecipe], userId: String, mood: Mood, client: SupabaseClient) async throws {
        let dateStr = RecipeFeedStore.dateString(for: .now)

        struct DailyInsertRow: Codable {
            let id: UUID
            let user_id: String
            let name: String
            let cook_time: String
            let servings: Int
            let emoji_cover: String
            let match_percent: Int
            let image_url: String?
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

        struct LegacyDailyInsertRow: Codable {
            let id: UUID
            let user_id: String
            let name: String
            let cook_time: String
            let servings: Int
            let emoji_cover: String
            let match_percent: Int
            let image_url: String?
            let photographer_name: String?
            let photographer_url: String?
            let meal_type: String
            let source: String
            let generated_date: String
            let description: String
            let difficulty: String
            let mood: String
        }

        for recipe in recipes {
            let row = DailyInsertRow(
                id: recipe.id,
                user_id: userId,
                name: recipe.name,
                cook_time: recipe.cookTime,
                servings: 2,
                emoji_cover: recipe.emojiCover,
                match_percent: recipe.matchPercent,
                image_url: recipe.imageUrl,
                photographer_name: recipe.photographerName,
                photographer_url: recipe.photographerUrl,
                meal_type: recipe.mealType.rawValue,
                source: RecipeSource.aiDaily.rawValue,
                generated_date: dateStr,
                description: recipe.description,
                difficulty: recipe.difficulty,
                mood: mood.rawValue,
                generation_type: recipe.generationType?.rawValue ?? generationType(for: recipe.mealType).rawValue,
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
                let legacy = LegacyDailyInsertRow(
                    id: recipe.id,
                    user_id: userId,
                    name: recipe.name,
                    cook_time: recipe.cookTime,
                    servings: 2,
                    emoji_cover: recipe.emojiCover,
                    match_percent: recipe.matchPercent,
                    image_url: recipe.imageUrl,
                    photographer_name: recipe.photographerName,
                    photographer_url: recipe.photographerUrl,
                    meal_type: recipe.mealType.rawValue,
                    source: RecipeSource.aiDaily.rawValue,
                    generated_date: dateStr,
                    description: recipe.description,
                    difficulty: recipe.difficulty,
                    mood: mood.rawValue
                )
                try? await client.from("recipes").upsert(legacy, onConflict: "id").execute()
            }

            // Save ingredients
            for ingredient in recipe.ingredients {
                struct IngRow: Codable {
                    let recipe_id: UUID
                    let name: String
                    let quantity: String
                    let pantry_item_id: UUID?
                    let substitution: String?
                }
                let ingRow = IngRow(
                    recipe_id: recipe.id,
                    name: ingredient.name,
                    quantity: ingredient.quantity,
                    pantry_item_id: ingredient.pantryItemId,
                    substitution: ingredient.substitution
                )
                try? await client.from("recipe_ingredients").insert(ingRow).execute()
            }

            // Save steps
            for (idx, step) in recipe.steps.enumerated() {
                struct SRow: Codable {
                    let recipe_id: UUID
                    let step_number: Int
                    let content: String
                }
                let stepRow = SRow(recipe_id: recipe.id, step_number: idx + 1, content: step)
                try? await client.from("recipe_steps").insert(stepRow).execute()
            }
        }
    }

    private static func generationType(for mealType: MealType) -> RecommendationGenerationType {
        switch mealType {
        case .breakfast: return .sectionBreakfast
        case .lunch: return .sectionLunch
        case .dinner, .snacks, .other: return .sectionDinner
        }
    }
}
