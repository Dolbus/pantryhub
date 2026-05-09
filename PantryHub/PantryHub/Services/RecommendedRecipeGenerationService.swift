import Foundation

enum RecommendedRecipeGenerationService {

    static let generationVersion = 1

    static func generateRecommendedRecipe(
        mood: Mood,
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        recentNames: [String],
        interactionSummary: String
    ) async -> FeedRecipe? {
        guard !pantryItems.isEmpty else { return nil }

        let pantryMarkdown = RecipeFeedService.buildPantryMarkdown(items: pantryItems)
        let today = RecipeFeedService.formattedDate(.now)
        let hour = Calendar.current.component(.hour, from: .now)
        let timeOfDay = RecipeFeedService.timeOfDayLabel(hour)

        let moodInstruction = moodPromptSection(mood)
        let allergenSection = buildAllergenSection(preferences.allergens)
        let dietarySection = buildDietarySection(preferences.dietaryPreferences)
        let recentSection = buildRecentSection(recentNames)
        let historySection = buildHistorySection(interactionSummary)

        let prompt = """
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
              "mealType": "Breakfast" or "Lunch" or "Dinner",
              "tags": ["Quick", "High Protein"],
              "ingredients": [{"name": "Cheddar Cheese", "pantryMatch": "Cheddar Cheese Sharp", "quantity": "1 cup", "substitution": null}],
              "steps": ["Step 1...", "Step 2..."],
              "substitutions": ["Use X instead of Y"],
              "deductionItems": [{"name": "Exact pantry name", "unit": "cup", "amount": 1, "isFractionalUnit": true}],
              "imageSearchQuery": "cheddar omelette"
            }
          ]
        }

        imageSearchQuery: A short 2-3 word food photography search term for finding a real photo of this dish.

        Do NOT include "id", "source", "generatedDate", or "matchPercent" fields — those are assigned by the app.

        Steps must explicitly mention when to add salt, pepper, spices, herbs, or condiments — do not omit seasoning steps.

        User's pantry:
        \(pantryMarkdown)

        Generate 1 delicious, practical, fully pantry-matched recipe now.
        """

        do {
            let jsonText: String
            do {
                jsonText = try await GeminiService.generateContentWithGrounding(prompt: prompt, requestJSON: true)
                print("[RecommendedGeneration] Gemini+grounding succeeded")
            } catch {
                print("[RecommendedGeneration] Grounding failed, using plain Gemini: \(error.localizedDescription)")
                jsonText = try await GeminiService.generateContent(
                    prompt: prompt, requestJSON: true,
                    modelOverride: GeminiService.recipeModel
                )
            }

            let recipes = try RecipeFeedService.parseRecipes(from: jsonText, pantryItems: pantryItems)
            guard var recipe = recipes.first else {
                print("[RecommendedGeneration] No recipe parsed from Gemini response")
                return nil
            }

            // Set recommended metadata
            recipe.source = .aiRecommended
            recipe.mood = mood.rawValue
            recipe.generationType = .recommended
            recipe.generationVersion = generationVersion

            // Compute score and tier via analyzeMatch
            let analysis = RecipeScoringEngine.analyzeMatch(
                ingredients: recipe.ingredients,
                pantryItems: pantryItems
            )
            recipe.matchPercent = Int(analysis.matchPercent.rounded())
            recipe.missingIngredientCount = analysis.unresolvedMissingNames.count
            recipe.missingIngredientsSummary = summary(for: analysis.unresolvedMissingNames)

            if analysis.unresolvedMissingNames.isEmpty && analysis.substitutionMatchCount == 0 {
                recipe.confidenceTier = .exact
                recipe.approvedSubstitutionsSummary = nil
            } else if analysis.unresolvedMissingNames.isEmpty && analysis.substitutionMatchCount > 0 {
                recipe.confidenceTier = .substitution
                recipe.approvedSubstitutionsSummary = analysis.substitutionSummary
            } else {
                recipe.confidenceTier = .fallback
                recipe.approvedSubstitutionsSummary = nil
            }

            print("[RecommendedGeneration] Generated '\(recipe.name)' with \(recipe.matchPercent)% pantry match, tier=\(recipe.confidenceTier.rawValue)")
            return recipe

        } catch {
            print("[RecommendedGeneration] Gemini generation failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Prompt Helpers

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

    private static func buildAllergenSection(_ allergens: [String]) -> String {
        guard !allergens.isEmpty else { return "" }
        return "\nALLERGENS (HARD BLOCK — SAFETY): The user is allergic to: \(allergens.joined(separator: ", ")). Do NOT include ANY recipe that contains these ingredients in any form. This is a safety requirement."
    }

    private static func buildDietarySection(_ dietary: [String]) -> String {
        guard !dietary.isEmpty else { return "" }
        return "\nDIETARY PREFERENCES: The user follows: \(dietary.joined(separator: ", ")). All recipes MUST comply."
    }

    private static func buildRecentSection(_ recentNames: [String]) -> String {
        guard !recentNames.isEmpty else { return "" }
        let list = recentNames.map { "- \($0)" }.joined(separator: "\n")
        return """

        DO NOT suggest any of these recently recommended recipes (last 30 days):
        \(list)
        Suggest a completely different recipe with a different name.
        """
    }

    private static func summary(for values: [String]) -> String? {
        let cleaned = values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !cleaned.isEmpty else { return nil }
        if cleaned.count <= 2 { return cleaned.joined(separator: ", ") }
        return cleaned.prefix(2).joined(separator: ", ") + " +\(cleaned.count - 2) more"
    }

    private static func buildHistorySection(_ summary: String) -> String {
        guard !summary.isEmpty else { return "" }
        return """

        User's cooking history & preferences:
        \(summary)
        Use this to understand what the user enjoys cooking.
        """
    }
}
