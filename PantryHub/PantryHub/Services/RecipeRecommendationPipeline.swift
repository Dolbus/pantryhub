import Foundation

enum RecipeRecommendationPipeline {

    static func generateDailySectionsResult(
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        mood: Mood,
        signals: RecommendationSignals = .empty
    ) async -> SectionGenerationResult {
        guard !pantryItems.isEmpty else {
            return SectionGenerationResult(recipes: [], exactCandidateCount: 0, substitutionCandidateCount: 0, fallbackCandidateCount: 0)
        }

        print("[Pipeline] Generating recipes via Gemini for mood=\(mood.rawValue)")

        do {
            let pantryMarkdown = RecipeFeedService.buildPantryMarkdown(items: pantryItems)
            let today = RecipeFeedService.formattedDate(.now)
            let hour = Calendar.current.component(.hour, from: .now)
            let timeOfDay = RecipeFeedService.timeOfDayLabel(hour)

            let allergenSection = buildAllergenSection(preferences.allergens)
            let dietarySection = buildDietarySection(preferences.dietaryPreferences)
            let moodInstructions = buildMoodSection(mood)
            let moodDistribution = buildMoodDistribution(mood)
            let recentSection = buildRecentSection(signals.recentlyCooked)

            let prompt = """
            You are a creative chef AI for PantryHub. Based on the user's pantry below, generate exactly 6 unique recipes. Return ONLY valid JSON (no markdown):

            {
              "recipes": [
                {
                  "name": "Recipe name",
                  "description": "One-sentence appetizing description",
                  "cookTime": "e.g. 25 min",
                  "difficulty": "EASY" or "MEDIUM" or "HARD",
                  "emojiCover": "🍝",
                  "mealType": "Breakfast" or "Lunch" or "Dinner",
                  "tags": ["Breakfast", "Quick", "High Protein"],
                  "ingredients": [{"name": "Refried Beans", "pantryMatch": "Refried Beans Fat Free", "quantity": "1 can", "substitution": null}],
                  "steps": ["Step 1...", "Step 2..."],
                  "substitutions": ["Use X instead of Y"],
                  "deductionItems": [{"name": "Exact pantry name", "unit": "tbsp", "amount": 2, "isFractionalUnit": true}]
                }
              ]
            }

            Do NOT include "id", "source", "generatedDate", or "matchPercent" fields — those are assigned by the app.

            ## Meal Category Guidelines
            For each recipe, assign the correct mealType based on globally recognised meal conventions:
            - "Breakfast": Morning meals — lighter, energising dishes suited to starting the day.
            - "Lunch": Midday meals — moderate portions with balanced nutrition.
            - "Dinner": Evening meals — heartier, more complex flavours.

            Use the user's pantry contents and dietary preferences as cultural context clues to suggest culturally appropriate meals for each time of day. Do NOT default to any single cuisine.

            Rules:
            \(moodDistribution)
            - Generate exactly 2 recipes per meal category (2 Breakfast, 2 Lunch, 2 Dinner). For each category, the FIRST recipe is the primary pick and the SECOND is a backup alternative.
            - Each recipe MUST use at least 70% of its ingredients from the pantry. Do NOT add random ingredients the user doesn't have.
            - For each ingredient from the pantry: set "name" to a short, natural culinary name and "pantryMatch" to the EXACT product name from the pantry list.
            - For each ingredient NOT in the pantry: set "pantryMatch" to null and provide a "substitution" with a pantry item that could replace it, or null if none.
            - Vary cuisines and cooking methods across recipes
            - Each deductionItems entry "name" must exactly match an item in the pantry
            - Steps must explicitly mention when to add salt, pepper, spices, herbs, or condiments — do not omit seasoning steps
            - description: One appetizing sentence, max 100 characters
            - difficulty: EASY for straightforward, MEDIUM for skill-required, HARD for complex multi-step.
            - deductionItems: only include items that exist in the pantry
            - Prioritize recipes that use ingredients expiring soonest
            - Today's date: \(today)
            - Current time of day: \(timeOfDay) (\(hour):00)
            \(moodInstructions)
            \(allergenSection)
            \(dietarySection)
            \(recentSection)

            User's pantry:
            \(pantryMarkdown)

            Generate 6 delicious, practical recipes they can make today.
            """

            let jsonText: String
            do {
                jsonText = try await GeminiService.generateContentWithGrounding(prompt: prompt, requestJSON: true)
                print("[Pipeline] Gemini+grounding succeeded")
            } catch {
                print("[Pipeline] Grounding failed, using plain Gemini: \(error.localizedDescription)")
                jsonText = try await GeminiService.generateContent(
                    prompt: prompt, requestJSON: true,
                    modelOverride: GeminiService.recipeModel
                )
            }

            var recipes = try RecipeFeedService.parseRecipes(from: jsonText, pantryItems: pantryItems)

            // Filter allergens first
            if !signals.hardBlocks.isEmpty {
                recipes = recipes.filter { recipe in
                    !RecipeScoringEngine.isHardBlocked(recipe: recipe, blockedIngredients: signals.hardBlocks)
                }
            }

            // Assign base metadata and compute trueMatchPercent via analyzeMatch
            for i in recipes.indices {
                recipes[i].mood = mood.rawValue
                recipes[i].source = .aiDaily
                recipes[i].generationType = generationType(for: recipes[i].mealType)

                let analysis = RecipeScoringEngine.analyzeMatch(
                    ingredients: recipes[i].ingredients,
                    pantryItems: pantryItems
                )
                recipes[i].matchPercent = Int(analysis.matchPercent.rounded())
                recipes[i].missingIngredientCount = analysis.unresolvedMissingNames.count
                recipes[i].missingIngredientsSummary = summary(for: analysis.unresolvedMissingNames)
                recipes[i].approvedSubstitutionsSummary = analysis.substitutionSummary

                // Assign confidence tier
                if analysis.unresolvedMissingNames.isEmpty && analysis.substitutionMatchCount == 0 {
                    recipes[i].confidenceTier = .exact
                } else if analysis.unresolvedMissingNames.isEmpty && analysis.substitutionMatchCount > 0 {
                    recipes[i].confidenceTier = .substitution
                } else {
                    recipes[i].confidenceTier = .fallback
                    recipes[i].approvedSubstitutionsSummary = nil
                }
            }

            // Apply 75/60 threshold filtering per meal type (keep up to 2 per meal)
            let mealTypes: [MealType] = [.breakfast, .lunch, .dinner]
            var selected: [FeedRecipe] = []
            var exactCount = 0
            var subCount = 0
            var fallbackCount = 0

            for mealType in mealTypes {
                let pool = recipes.filter { $0.mealType == mealType }
                let preferred = pool.filter { $0.matchPercent > 75 && $0.confidenceTier != .fallback }
                let preferredIds = Set(preferred.map(\.id))
                let fallback = pool.filter { $0.matchPercent > 60 && !preferredIds.contains($0.id) }

                var picked: [FeedRecipe] = []
                picked.append(contentsOf: preferred.prefix(2))
                if picked.count < 2 {
                    let remaining = fallback.filter { f in !picked.contains(where: { $0.id == f.id }) }
                    picked.append(contentsOf: remaining.prefix(2 - picked.count))
                }
                // Last-resort: if still empty, take highest-scoring recipe for this meal type
                if picked.isEmpty, let best = pool.max(by: { $0.matchPercent < $1.matchPercent }) {
                    picked.append(best)
                }

                for r in picked {
                    switch r.confidenceTier {
                    case .exact: exactCount += 1
                    case .substitution: subCount += 1
                    case .fallback: fallbackCount += 1
                    }
                }
                selected.append(contentsOf: picked)
            }

            // Reassign sectionRank after filtering
            var mealCounts: [MealType: Int] = [:]
            for i in selected.indices {
                let mt = selected[i].mealType
                let rank = (mealCounts[mt, default: 0]) + 1
                selected[i].sectionRank = rank
                mealCounts[mt] = rank
            }

            print("[Pipeline] Gemini generated \(selected.count) recipes for mood=\(mood.rawValue)")
            return SectionGenerationResult(
                recipes: selected,
                exactCandidateCount: exactCount,
                substitutionCandidateCount: subCount,
                fallbackCandidateCount: fallbackCount
            )

        } catch {
            print("[Pipeline] Gemini generation failed: \(error.localizedDescription)")
            return SectionGenerationResult(recipes: [], exactCandidateCount: 0, substitutionCandidateCount: 0, fallbackCandidateCount: 0)
        }
    }

    static func generateDailySections(
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        mood: Mood,
        signals: RecommendationSignals = .empty
    ) async -> [FeedRecipe] {
        let result = await generateDailySectionsResult(
            pantryItems: pantryItems,
            preferences: preferences,
            mood: mood,
            signals: signals
        )
        return result.recipes
    }

    static func generateDailyFeed(
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        mood: Mood,
        signals: RecommendationSignals = .empty
    ) async -> [FeedRecipe] {
        await generateDailySections(
            pantryItems: pantryItems,
            preferences: preferences,
            mood: mood,
            signals: signals
        )
    }

    // MARK: - Prompt Sections

    private static func buildMoodDistribution(_ mood: Mood) -> String {
        switch mood {
        case .tired:
            return "- Generate exactly 6 recipes: 2 Breakfast, 2 Lunch, 2 Dinner (all under 20 min)"
        case .normal:
            return "- Generate exactly 6 recipes: 2 Breakfast, 2 Lunch, 2 Dinner (20-45 min range)"
        case .cooking:
            return "- Generate exactly 6 recipes: 2 Breakfast, 2 Lunch, 2 Dinner (45+ min, complex)"
        }
    }

    private static func buildMoodSection(_ mood: Mood) -> String {
        switch mood {
        case .tired:
            return """

            MOOD: TIRED — The user is tired. ONLY generate recipes that take under 20 minutes total cook time. Every recipe must have cookTime under 20 min. Use difficulty EASY for all recipes. Prefer no-cook, one-pot, or minimal-effort recipes.
            """
        case .cooking:
            return """

            MOOD: COOKING — The user wants a challenge. ONLY generate recipes that take longer than 45 minutes. Every recipe must have cookTime above 45 min. Use MEDIUM and HARD difficulty. Include complex, multi-step, weekend-style dishes with advanced techniques.
            """
        case .normal:
            return """

            MOOD: NORMAL — Generate recipes that take between 20 and 45 minutes total cook time. Every recipe must have cookTime in the 20–45 minute range. Mix EASY and MEDIUM difficulty.
            """
        }
    }

    private static func buildAllergenSection(_ allergens: [String]) -> String {
        guard !allergens.isEmpty else { return "" }
        return """

        ALLERGENS (HARD BLOCK): The user is allergic to: \(allergens.joined(separator: ", ")). Do NOT include ANY recipe that contains these ingredients in any form. This is a safety requirement.
        """
    }

    private static func buildDietarySection(_ dietary: [String]) -> String {
        guard !dietary.isEmpty else { return "" }
        return """

        DIETARY PREFERENCES: The user follows: \(dietary.joined(separator: ", ")). All recipes MUST comply with these dietary restrictions.
        """
    }

    private static func buildRecentSection(_ recentlyCooked: [CookedRecipeEntry]) -> String {
        guard !recentlyCooked.isEmpty else { return "" }
        let names = recentlyCooked.prefix(10).map { "- \($0.recipeName)" }.joined(separator: "\n")
        return """

        DO NOT suggest any of these recently cooked recipes:
        \(names)
        Suggest completely different recipes.
        """
    }

    // MARK: - Helpers

    private static func generationType(for mealType: MealType) -> RecommendationGenerationType {
        switch mealType {
        case .breakfast: return .sectionBreakfast
        case .lunch: return .sectionLunch
        case .dinner: return .sectionDinner
        case .snacks, .other: return .sectionDinner
        }
    }

    private static func summary(for values: [String]) -> String? {
        let cleaned = values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !cleaned.isEmpty else { return nil }
        if cleaned.count <= 2 {
            return cleaned.joined(separator: ", ")
        }
        return cleaned.prefix(2).joined(separator: ", ") + " +\(cleaned.count - 2) more"
    }
}
