//
//  RecommendedRecipeService.swift
//  PantryHub
//
//  Generates the "Recommended For You" recipe with a dedicated AI call.
//  Produces exactly 1 recipe per mood (mood = user's selected mood).
//  Uses a 3-step AI fallback chain: Gemini+Grounding → Gemini plain → OpenAI.
//  Tracks recommendation history to avoid repeats within 30 days.
//

import Foundation
import Supabase

enum RecommendedRecipeService {

    // MARK: - Generate 1 Recommended Recipe for a Mood

    /// Generates exactly 1 personalized recipe for the given mood using the
    /// dedicated recommended-recipe orchestration service.
    static func generateRecommended(
        mood: Mood,
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        recentNames: [String],
        interactionSummary: String
    ) async throws -> FeedRecipe? {
        let recipe = await RecommendedRecipeGenerationService.generateRecommendedRecipe(
            mood: mood,
            pantryItems: pantryItems,
            preferences: preferences,
            recentNames: recentNames,
            interactionSummary: interactionSummary
        )
        return recipe
    }

    // MARK: - 3-Step AI Fallback Chain

    /// Tries Gemini+Grounding → Gemini plain → OpenAI. Throws only if all 3 fail.
    private static func callAIChain(prompt: String) async throws -> String {
        // Step 1: Gemini with Google Search grounding
        do {
            let result = try await GeminiService.generateContentWithGrounding(prompt: prompt, requestJSON: true)
            print("[Recommended] Success via Gemini + grounding")
            return result
        } catch {
            print("[Recommended] Gemini+grounding failed: \(error.localizedDescription)")
        }

        // Step 2: Plain Gemini (no grounding, different model)
        do {
            let result = try await GeminiService.generateContent(
                prompt: prompt, requestJSON: true,
                modelOverride: "gemini-2.5-flash"
            )
            print("[Recommended] Success via Gemini plain")
            return result
        } catch {
            print("[Recommended] Gemini plain failed: \(error.localizedDescription)")
        }

        // Step 3: OpenAI GPT-5.2
        do {
            let result = try await OpenAIService.generateContent(prompt: prompt)
            print("[Recommended] Success via OpenAI")
            return result
        } catch {
            print("[Recommended] OpenAI failed: \(error.localizedDescription)")
            throw RecommendedRecipeError.allProvidersFailed
        }
    }

    // MARK: - 30-Day History

    /// Fetches recipe names recommended in the last N days to avoid repeats.
    static func fetchRecentNames(userId: String, days: Int = 30) async -> [String] {
        guard let client = SupabaseService.client else { return [] }
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let cutoffStr = RecipeFeedStore.dateString(for: cutoff)

        do {
            let rows: [RecommendationNameRow] = try await client
                .from("recommendation_history")
                .select("recipe_name")
                .eq("user_id", value: userId)
                .gte("recommended_date", value: cutoffStr)
                .execute()
                .value
            return rows.map { $0.recipe_name.lowercased() }
        } catch {
            print("[Recommended] Fetch history failed: \(error)")
            return []
        }
    }

    /// Records which recipe was recommended today for the 30-day no-repeat check.
    static func saveToHistory(userId: String, recipe: FeedRecipe, mood: Mood, pantryItems: [PantryItem]) async {
        guard let client = SupabaseService.client else { return }
        let todayStr = RecipeFeedStore.dateString(for: .now)
        let expiryTriggered = RecipeScoringEngine.recipeExpiryBand(recipe: recipe, pantryItems: pantryItems).rawValue >= ExpiryBand.high.rawValue

        let row = RecommendationHistoryInsertRow(
            user_id: userId,
            recipe_name: recipe.name,
            recipe_id: recipe.id,
            mood: mood.rawValue,
            recommended_date: todayStr,
            expiry_triggered: expiryTriggered
        )
        do {
            try await client.from("recommendation_history")
                .upsert(row, onConflict: "user_id,mood,recommended_date")
                .execute()
        } catch {
            print("[Recommended] Save history failed for \(recipe.name): \(error)")
        }
    }

    // MARK: - Prompt

    private static func buildPrompt(
        mood: Mood,
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        recentNames: [String],
        interactionSummary: String
    ) -> String {
        let pantryMarkdown = RecipeFeedService.buildPantryMarkdown(items: pantryItems)
        let today = RecipeFeedService.formattedDate(.now)
        let hour = Calendar.current.component(.hour, from: .now)
        let timeOfDay = RecipeFeedService.timeOfDayLabel(hour)

        let moodInstruction = moodPromptSection(mood)

        let allergenSection: String = {
            guard !preferences.allergens.isEmpty else { return "" }
            return "\nALLERGENS (HARD BLOCK — SAFETY): The user is allergic to: \(preferences.allergens.joined(separator: ", ")). Do NOT include ANY recipe that contains these ingredients in any form. This is a safety requirement."
        }()

        let dietarySection: String = {
            guard !preferences.dietaryPreferences.isEmpty else { return "" }
            return "\nDIETARY PREFERENCES: The user follows: \(preferences.dietaryPreferences.joined(separator: ", ")). All recipes MUST comply."
        }()

        let recentSection: String = {
            guard !recentNames.isEmpty else { return "" }
            let list = recentNames.map { "- \($0)" }.joined(separator: "\n")
            return """

            DO NOT suggest any of these recently recommended recipes (last 30 days):
            \(list)
            Suggest a completely different recipe with a different name.
            """
        }()

        let historySection: String = {
            guard !interactionSummary.isEmpty else { return "" }
            return """

            User's cooking history & preferences:
            \(interactionSummary)
            Use this to understand what the user enjoys cooking.
            """
        }()

        return """
        You are PantryHub's personal recipe advisor. Your job is to suggest exactly 1 highly personalized recipe for the user. This must feel hand-picked for THIS user based on what they actually have.

        \(moodInstruction)

        CRITICAL RULES:
        - Every single ingredient MUST exist in the user's pantry below. Do NOT add any ingredient the user does not have. This is non-negotiable — check every ingredient against the pantry list.
        - PRIORITIZE recipes that use ingredients expiring soonest. If an item says [EXPIRES IN 1 DAY(S) — USE FIRST] or [EXPIRED], build a recipe around it.
        - The recipe should use as many pantry items as practical — maximize what gets used up.
        - This must feel personal and useful, not generic. Think about what real combinations of the user's actual ingredients make a delicious meal.
        - For each ingredient: "name" = short culinary name (e.g. "Cheddar Cheese"), "pantryMatch" = the EXACT product name from the pantry list below. This matching is critical.
        \(allergenSection)
        \(dietarySection)
        \(recentSection)
        \(historySection)

        Today: \(today)
        Time of day: \(timeOfDay) (\(hour):00)

        Return ONLY valid JSON (no markdown, no code blocks):
        {
          "recipes": [
            {
              "name": "Recipe name",
              "description": "One appetizing sentence, max 100 characters",
              "cookTime": "e.g. 15 min",
              "difficulty": "EASY" or "MEDIUM" or "HARD",
              "emojiCover": "🍳",
              "mealType": "Breakfast" or "Lunch" or "Dinner" or "Snacks",
              "tags": ["Quick", "High Protein"],
              "ingredients": [{"name": "Cheddar Cheese", "pantryMatch": "Cheddar Cheese Sharp", "quantity": "1 cup", "substitution": null}],
              "steps": ["Step 1...", "Step 2..."],
              "substitutions": ["Use X instead of Y"],
              "deductionItems": [{"name": "Exact pantry name", "unit": "cup", "amount": 1, "isFractionalUnit": true}],
              "imageSearchQuery": "cheddar omelette"
            }
          ]
        }

        imageSearchQuery: A short 2-3 word food photography search term for finding a real photo of this dish. Use the dish name or main visual element — e.g. "chickpea curry", "avocado toast", "beef stir fry".

        Do NOT include "id", "source", "generatedDate", or "matchPercent" fields — those are assigned by the app.

        User's pantry:
        \(pantryMarkdown)

        Generate 1 delicious, practical, fully pantry-matched recipe now.
        """
    }

    private static func moodPromptSection(_ mood: Mood) -> String {
        switch mood {
        case .tired:
            return """
            MOOD: TIRED — The user wants something fast and effortless.
            Generate exactly 1 recipe that takes UNDER 20 MINUTES total cook time.
            Difficulty MUST be EASY. Prefer no-cook, one-pot, or minimal-effort recipes.
            """
        case .normal:
            return """
            MOOD: NORMAL — The user wants a solid everyday meal.
            Generate exactly 1 recipe that takes BETWEEN 20 AND 40 MINUTES total cook time.
            Difficulty should be EASY or MEDIUM. A balanced, practical recipe.
            """
        case .cooking:
            return """
            MOOD: COOKING — The user wants a rewarding cooking experience.
            Generate exactly 1 recipe that takes OVER 40 MINUTES total cook time.
            Difficulty should be MEDIUM or HARD. Include advanced techniques or multi-step preparation.
            """
        }
    }
}

// MARK: - Errors

enum RecommendedRecipeError: LocalizedError {
    case allProvidersFailed

    var errorDescription: String? {
        switch self {
        case .allProvidersFailed:
            return "Couldn't generate a recommendation. Please try again."
        }
    }
}

// MARK: - Supabase DTOs

private struct RecommendationNameRow: Codable {
    let recipe_name: String
}

private struct RecommendationHistoryInsertRow: Codable {
    let user_id: String
    let recipe_name: String
    let recipe_id: UUID
    let mood: String
    let recommended_date: String
    let expiry_triggered: Bool
}
