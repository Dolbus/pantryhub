import Foundation

enum RecipeScoringEngine {

    // MARK: - Match Analysis Result

    struct MatchAnalysis {
        let matchPercent: Double
        let directMatchCount: Int
        let substitutionMatchCount: Int
        let unresolvedMissingNames: [String]
        let substitutionSummary: String?
    }

    // MARK: - Full Match Analysis Helper

    static func analyzeMatch(
        ingredients: [RecipeIngredient],
        pantryItems: [PantryItem]
    ) -> MatchAnalysis {
        guard !ingredients.isEmpty else {
            return MatchAnalysis(matchPercent: 0, directMatchCount: 0, substitutionMatchCount: 0, unresolvedMissingNames: [], substitutionSummary: nil)
        }

        let pantryNames = pantryItems.map { $0.name.lowercased() }
        var directCount = 0
        var subCount = 0
        var unresolved: [String] = []
        var subDescriptions: [String] = []
        var score = 0.0

        for ingredient in ingredients {
            if ingredient.pantryItemId != nil {
                score += 1.0
                directCount += 1
            } else if let sub = ingredient.substitution, !sub.isEmpty,
                      fuzzyMatch(sub, in: pantryNames) {
                score += 0.5
                subCount += 1
                subDescriptions.append("\(ingredient.name) → \(sub)")
            } else {
                unresolved.append(ingredient.name)
            }
        }

        let percent = (score / Double(ingredients.count)) * 100
        let subSummary: String? = subDescriptions.isEmpty ? nil : subDescriptions.prefix(2).joined(separator: ", ")

        return MatchAnalysis(
            matchPercent: percent,
            directMatchCount: directCount,
            substitutionMatchCount: subCount,
            unresolvedMissingNames: unresolved,
            substitutionSummary: subSummary
        )
    }

    // MARK: - True Match % Calculator

    /// Computes match percentage using `pantryItemId` for direct matches (1.0)
    /// and per-ingredient substitution for partial credit (0.5).
    static func trueMatchPercent(
        recipe: FeedRecipe,
        pantryItems: [PantryItem]
    ) -> Double {
        trueMatchPercent(ingredients: recipe.ingredients, pantryItems: pantryItems)
    }

    /// Ingredients-level overload for use with SuggestedRecipe or any ingredient list.
    static func trueMatchPercent(
        ingredients: [RecipeIngredient],
        pantryItems: [PantryItem]
    ) -> Double {
        guard !ingredients.isEmpty else { return 0 }

        let pantryNames = pantryItems.map { $0.name.lowercased() }
        var score = 0.0

        for ingredient in ingredients {
            if ingredient.pantryItemId != nil {
                score += 1.0
            } else if let sub = ingredient.substitution, !sub.isEmpty,
                      fuzzyMatch(sub, in: pantryNames) {
                score += 0.5
            }
        }

        return (score / Double(ingredients.count)) * 100
    }


    // MARK: - Strict 100% Pantry Match (every ingredient has a pantryItemId)

    static func isFullPantryMatch(recipe: FeedRecipe) -> Bool {
        guard !recipe.ingredients.isEmpty else { return false }
        return recipe.ingredients.allSatisfy { $0.pantryItemId != nil }
    }

    // MARK: - Expiry Band for a Recipe

    static func recipeExpiryBand(
        recipe: FeedRecipe,
        pantryItems: [PantryItem]
    ) -> ExpiryBand {
        var highest: ExpiryBand = .low
        for ingredient in recipe.ingredients {
            guard let pid = ingredient.pantryItemId,
                  let item = pantryItems.first(where: { $0.id == pid }) else { continue }
            let band = ExpiryBand.band(for: item.expiryDate)
            if band > highest { highest = band }
        }
        return highest
    }

    // MARK: - Expiry Indicator for Card Display

    static func expiryIndicator(
        recipe: FeedRecipe,
        pantryItems: [PantryItem]
    ) -> (show: Bool, text: String?) {
        for ingredient in recipe.ingredients {
            guard let pid = ingredient.pantryItemId,
                  let item = pantryItems.first(where: { $0.id == pid }),
                  let expiry = item.expiryDate else { continue }
            let band = ExpiryBand.band(for: expiry)
            if band == .critical || band == .high {
                let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 0
                let label = days <= 1 ? "Expiring today" : "Expires in \(days)d"
                return (true, "Uses \(item.name.lowercased()) — \(label)")
            }
        }
        return (false, nil)
    }

    // MARK: - Hard-Block Check (merged allergens + preference items)

    static func isHardBlocked(
        recipe: FeedRecipe,
        blockedIngredients: Set<String>
    ) -> Bool {
        guard !blockedIngredients.isEmpty else { return false }
        let ingredientNames = recipe.ingredients.map { $0.name.lowercased() }
        let recipeName = recipe.name.lowercased()
        let allText = ingredientNames + [recipeName]
        return blockedIngredients.contains { blocked in
            allText.contains { $0.contains(blocked) }
        }
    }

    // MARK: - Simplified Taste Score

    static func tasteScore(
        recipe: FeedRecipe,
        cookedRecipes: [CookedRecipeEntry],
        savedRecipeNames: Set<String>,
        softAvoids: Set<String>
    ) -> Double {
        var score = 0.0
        let nameLower = recipe.name.lowercased()

        let cookedMatches = cookedRecipes.filter { $0.recipeName.lowercased() == nameLower }
        if !cookedMatches.isEmpty {
            score += 15
            if let bestRating = cookedMatches.compactMap(\.rating).max(), bestRating >= 4 {
                score += 10
            }
        }

        if savedRecipeNames.contains(nameLower) {
            score += 12
        }

        let ingredientNames = recipe.ingredients.map { $0.name.lowercased() }
        if !softAvoids.isEmpty {
            let avoidCount = ingredientNames.filter { name in
                softAvoids.contains { name.contains($0) }
            }.count
            score -= Double(avoidCount) * 5
        }

        return score
    }

    // MARK: - Seasonal Bonus

    static func seasonalBonus(for recipe: FeedRecipe) -> Double {
        let month = Calendar.current.component(.month, from: .now)
        let seasonalItems = seasonalIngredients(for: month)
        guard !seasonalItems.isEmpty else { return 0 }

        let ingredientNames = recipe.ingredients.map { $0.name.lowercased() }
        var matches = 0
        for seasonal in seasonalItems {
            if ingredientNames.contains(where: { $0.contains(seasonal) || seasonal.contains($0) }) {
                matches += 1
            }
        }
        return matches >= 2 ? 10 : (matches == 1 ? 5 : 0)
    }

    // MARK: - Fuzzy Matching

    private static func fuzzyMatch(_ name: String, in pantryNames: [String]) -> Bool {
        let lower = name.lowercased()
        return pantryNames.contains {
            $0.contains(lower) || lower.contains($0)
        }
    }

    // MARK: - Seasonal Ingredients by Month

    private static func seasonalIngredients(for month: Int) -> [String] {
        switch month {
        case 1:  // January
            return ["citrus", "orange", "grapefruit", "kale", "leek", "turnip", "cabbage", "parsnip", "beet", "sweet potato"]
        case 2:  // February
            return ["citrus", "orange", "grapefruit", "kale", "Brussels sprout", "turnip", "cabbage", "parsnip", "beet"]
        case 3:  // March
            return ["asparagus", "pea", "leek", "artichoke", "spinach", "radish", "strawberry", "rhubarb", "lettuce"]
        case 4:  // April
            return ["asparagus", "pea", "artichoke", "spinach", "radish", "strawberry", "rhubarb", "spring onion", "mint"]
        case 5:  // May
            return ["strawberry", "asparagus", "pea", "cherry", "apricot", "zucchini", "green bean", "cucumber", "mint"]
        case 6:  // June
            return ["tomato", "peach", "cherry", "blueberry", "watermelon", "zucchini", "corn", "cucumber", "basil"]
        case 7:  // July
            return ["tomato", "peach", "blueberry", "watermelon", "corn", "bell pepper", "eggplant", "fig", "basil"]
        case 8:  // August
            return ["tomato", "peach", "corn", "bell pepper", "eggplant", "melon", "fig", "plum", "basil", "zucchini"]
        case 9:  // September
            return ["apple", "pear", "grape", "fig", "squash", "sweet potato", "pumpkin", "beet", "broccoli"]
        case 10: // October
            return ["apple", "pear", "pumpkin", "squash", "sweet potato", "cranberry", "Brussels sprout", "cauliflower"]
        case 11: // November
            return ["apple", "pear", "cranberry", "squash", "sweet potato", "pumpkin", "Brussels sprout", "parsnip", "kale"]
        case 12: // December
            return ["citrus", "orange", "cranberry", "pomegranate", "kale", "sweet potato", "parsnip", "turnip", "beet"]
        default:
            return []
        }
    }
}
