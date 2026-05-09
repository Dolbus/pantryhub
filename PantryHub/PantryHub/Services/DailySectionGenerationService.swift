import Foundation

enum DailySectionGenerationService {

    static let generationVersion = 1

    static func generateDailySectionsResult(
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        mood: Mood,
        signals: RecommendationSignals = .empty,
        generationSource: RecommendationGenerationSource = .onDemand
    ) async -> SectionGenerationResult {
        var result = await RecipeRecommendationPipeline.generateDailySectionsResult(
            pantryItems: pantryItems,
            preferences: preferences,
            mood: mood,
            signals: signals
        )

        for index in result.recipes.indices {
            result.recipes[index].generationVersion = generationVersion
            result.recipes[index].generationSource = generationSource
        }

        return result
    }

    static func generateDailySections(
        pantryItems: [PantryItem],
        preferences: UserPreferences,
        mood: Mood,
        signals: RecommendationSignals = .empty,
        generationSource: RecommendationGenerationSource = .onDemand
    ) async -> [FeedRecipe] {
        var recipes = await RecipeRecommendationPipeline.generateDailySections(
            pantryItems: pantryItems,
            preferences: preferences,
            mood: mood,
            signals: signals
        )

        for index in recipes.indices {
            recipes[index].generationVersion = generationVersion
            recipes[index].generationSource = generationSource
        }

        return recipes
    }
}
