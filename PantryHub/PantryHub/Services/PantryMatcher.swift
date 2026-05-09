import Foundation

/// Centralized ingredient-to-pantry matching logic used by all recipe services.
enum PantryMatcher {

    /// Returns the UUID of the best-matching pantry item for the given ingredient name, or nil.
    static func resolveId(name: String, pantryItems: [PantryItem]) -> UUID? {
        bestMatch(name: name, pantryItems: pantryItems)?.id
    }

    /// Returns the best-matching PantryItem for the given ingredient name, or nil.
    static func matchItem(name: String, pantryItems: [PantryItem]) -> PantryItem? {
        bestMatch(name: name, pantryItems: pantryItems)
    }

    // MARK: - Tiered matching

    private static func bestMatch(name: String, pantryItems: [PantryItem]) -> PantryItem? {
        let ingredientLower = normalize(name)
        guard !ingredientLower.isEmpty else { return nil }

        let normalizedPantryItems = pantryItems.map { item in
            (item: item, normalizedName: normalize(item.name))
        }

        // Tier 1: exact match (case-insensitive)
        if let exact = normalizedPantryItems.first(where: { $0.normalizedName == ingredientLower })?.item {
            return exact
        }

        let ingredientWords = ingredientLower.split(separator: " ").map(String.init)

        // Tier 2: every word in the ingredient appears in the pantry name.
        // e.g. "refried beans" matches "refried beans fat free"
        if ingredientWords.count >= 2,
           let tokenMatch = normalizedPantryItems.first(where: { entry in
               ingredientWords.allSatisfy { entry.normalizedName.contains($0) }
           })?.item {
            return tokenMatch
        }

        // Tier 3: broader substring matching for longer or multi-word ingredients.
        // This helps recipe ingredient names like "olive oil" match branded pantry names.
        let canUseLooseFallback = ingredientLower.count >= 2
        let allowSubstringMatch = ingredientLower.count >= 4 || ingredientWords.count >= 2
        if canUseLooseFallback, allowSubstringMatch,
           let substringMatch = normalizedPantryItems.first(where: { entry in
               entry.normalizedName.contains(ingredientLower) || ingredientLower.contains(entry.normalizedName)
           })?.item {
            return substringMatch
        }

        // Tier 4: use the longest meaningful token instead of the first token.
        // This avoids weak modifiers like "fresh" or "extra" driving the match.
        if canUseLooseFallback,
           let significantWord = longestSignificantWord(in: ingredientWords),
           let wordMatch = normalizedPantryItems.first(where: { entry in
               entry.normalizedName.contains(significantWord)
           })?.item {
            return wordMatch
        }

        return nil
    }

    private static func normalize(_ text: String) -> String {
        text
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private static func longestSignificantWord(in words: [String]) -> String? {
        let stopWords: Set<String> = [
            "and", "boneless", "classic", "cooked", "diced", "extra",
            "fat", "free", "fresh", "frozen", "grated", "ground",
            "large", "low", "medium", "minced", "organic", "original",
            "plain", "raw", "reduced", "shredded", "skinless", "sliced",
            "small", "unsalted", "virgin", "whole"
        ]

        return words
            .filter { $0.count > 3 && !stopWords.contains($0) }
            .max { $0.count < $1.count }
    }
}
