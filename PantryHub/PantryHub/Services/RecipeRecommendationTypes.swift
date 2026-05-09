import Foundation

struct RecommendationSignals {
    var hardBlocks: Set<String> = []
    var softAvoids: Set<String> = []
    var recentlyCooked: [CookedRecipeEntry] = []
    var savedRecipeNames: Set<String> = []

    static let empty = RecommendationSignals()
}

struct GenerationRunRecord {
    let userId: String
    let generatedDate: String
    let mood: String
    let generationType: RecommendationGenerationType
    let source: RecommendationGenerationSource
    let status: String
    let exactCandidateCount: Int
    let substitutionCandidateCount: Int
    let fallbackCandidateCount: Int
    let failureReason: String?
}

struct SectionGenerationResult {
    var recipes: [FeedRecipe]
    let exactCandidateCount: Int
    let substitutionCandidateCount: Int
    let fallbackCandidateCount: Int
}
