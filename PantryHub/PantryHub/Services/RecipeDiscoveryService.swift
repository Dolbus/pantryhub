//
//  RecipeDiscoveryService.swift
//  PantryHub
//
//  MARK: - UNUSED - Review before deleting
//  This service is not currently called from any UI. Kept for potential future use.
//  Finds recipes via Gemini + Google Search grounding. Matches to pantry, suggests substitutions.
//

import Foundation

enum RecipeDiscoveryService {
    /// Recipe count: 4 recipes when pantry has 4+ items; fewer for small pantries.
    private static func recipeCount(for pantryCount: Int) -> Int {
        pantryCount >= 4 ? 4 : min(2, max(1, pantryCount))
    }

    /// Build markdown pantry snapshot for LLM context (categories, quantities, fullness).
    private static func buildPantryMarkdown(items: [PantryItem]) -> String {
        let grouped = Dictionary(grouping: items) { $0.category }
        let order: [ItemCategory] = [.dairy, .meat, .seafood, .produce, .bakery, .beverages, .snacks, .leftovers]
        var lines: [String] = []
        for cat in order {
            guard let catItems = grouped[cat], !catItems.isEmpty else { continue }
            lines.append("## \(cat.rawValue)")
            for item in catItems {
                let unitsDesc = item.units.enumerated().map { "unit \($0.offset + 1): \(Int($0.element.fullness * 100))% full" }.joined(separator: ", ")
                let loc = (item.location != .shelf && item.location != .unassigned) ? ", \(item.location.rawValue)" : ""
                lines.append("- \(item.name) (\(item.units.count) unit(s), \(unitsDesc)\(loc))")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Find recipes with ≥85% pantry match, suggest substitutions. Returns 1–5 recipes by pantry size.
    static func findRecipe(pantryItems: [PantryItem]) async throws -> RecipeMessage {
        guard !pantryItems.isEmpty else {
            return RecipeMessage(
                text: "Add items to your pantry first (scan photos or add manually), then I can suggest recipes.",
                sender: .assistant
            )
        }

        let pantryMarkdown = buildPantryMarkdown(items: pantryItems)
        let count = recipeCount(for: pantryItems.count)

        let prompt = """
        You are a recipe assistant. Search the web for \(count) recipes that each use at least 85% of ingredients from the user's pantry. Return ONLY valid JSON (no markdown):

        {
          "recipes": [
            {
              "name": "Recipe name",
              "cookTime": "e.g. 25 min",
              "emojiCover": "🍝",
              "tags": ["Breakfast" or "Lunch" or "Dinner" or "Snacks", "Quick", "Vegetarian", etc],
              "ingredients": [{"name": "Ingredient name", "quantity": "2 tbsp"}],
              "steps": ["Step 1...", "Step 2..."],
              "substitutions": ["Use X instead of Y from pantry"],
              "deductions": [{"pantryItemName": "Exact pantry name", "unit": "tbsp", "amount": 2, "isFractionalUnit": true}]
            }
          ]
        }

        Rules:
        - Return exactly \(count) recipes in the "recipes" array
        - Match pantryItemName exactly to items in the pantry
        - For deductions: use "tbsp","cup","fillet","unit" etc. isFractionalUnit true for tbsp/cup
        - substitutions: If the recipe needs X and the user has Y in their pantry, suggest "Use Y instead of X"
        - Only include deductions for items in the pantry
        - Steps must explicitly mention when to add salt, pepper, spices, herbs, or condiments — do not omit seasoning steps
        - Vary the recipes (different cuisines, cooking methods)
        - tags: Include meal type (Breakfast, Lunch, Dinner, or Snacks) plus 1-2 descriptors (Quick, Vegetarian, High Protein, etc)

        User's pantry:
        \(pantryMarkdown)

        Find \(count) delicious recipes they can make now.
        """

        let jsonText: String
        do {
            jsonText = try await GeminiService.generateContentWithGrounding(prompt: prompt, requestJSON: true)
        } catch {
            print("[RecipeDiscovery] Grounding API failed: \(error.localizedDescription)")
            do {
                jsonText = try await GeminiService.generateContent(prompt: prompt, requestJSON: true, modelOverride: GeminiService.recipeModel)
            } catch {
                print("[RecipeDiscovery] Fallback API also failed: \(error.localizedDescription)")
                return fallbackRecipeMessage()
            }
        }

        do {
            let recipes = try parseRecipes(from: jsonText, pantryItems: pantryItems)
            guard !recipes.isEmpty else {
                print("[RecipeDiscovery] API returned empty recipes array")
                return fallbackRecipeMessage()
            }
            return RecipeMessage(
                text: formatRecipeIntro(recipes: recipes),
                sender: .assistant,
                suggestedRecipes: recipes
            )
        } catch {
            #if DEBUG
            // Wrapped: response preview can echo pantry contents back from the LLM.
            print("[RecipeDiscovery] Parse failed: \(error.localizedDescription). Response preview: \(String(jsonText.prefix(200)))...")
            #else
            print("[RecipeDiscovery] Parse failed: \(error.localizedDescription)")
            #endif
            return fallbackRecipeMessage()
        }
    }

    private static func parseRecipes(from jsonText: String, pantryItems: [PantryItem]) throws -> [SuggestedRecipe] {
        let clean = JSONExtractor.extract(from: jsonText)
        guard let data = clean.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let recipesArray = json["recipes"] as? [[String: Any]] else {
            throw RecipeDiscoveryError.parseFailed
        }

        var results: [SuggestedRecipe] = []
        for recipeObj in recipesArray {
            if var recipe = try? parseSingleRecipe(from: recipeObj, pantryItems: pantryItems) {
                if !pantryItems.isEmpty {
                    recipe.matchPercent = Int(RecipeScoringEngine.trueMatchPercent(
                        ingredients: recipe.ingredients, pantryItems: pantryItems
                    ))
                }
                results.append(recipe)
            }
        }
        return results
    }

    private static func parseSingleRecipe(from json: [String: Any], pantryItems: [PantryItem]) throws -> SuggestedRecipe {
        guard let name = json["name"] as? String else {
            throw RecipeDiscoveryError.parseFailed
        }

        let cookTime = json["cookTime"] as? String ?? "30 min"
        let matchPercent = (json["matchPercent"] as? Int) ?? (json["matchPercent"] as? Double).map { Int($0) } ?? 0
        let emojiCover = json["emojiCover"] as? String ?? "🍳"
        var tags: [String] = []
        if let arr = json["tags"] as? [String] {
            tags = arr
        }

        var ingredients: [RecipeIngredient] = []
        if let arr = json["ingredients"] as? [[String: Any]] {
            for ing in arr {
                let iname = ing["name"] as? String ?? ""
                let qty = ing["quantity"] as? String ?? ""
                let pid = PantryMatcher.resolveId(name: iname, pantryItems: pantryItems)
                ingredients.append(RecipeIngredient(name: iname, quantity: qty, pantryItemId: pid))
            }
        }

        var steps: [String] = []
        if let arr = json["steps"] as? [String] {
            steps = arr
        }

        var substitutions: [String] = []
        if let arr = json["substitutions"] as? [String] {
            substitutions = arr
        }

        var deductionItems: [DeductionItem] = []
        if let arr = json["deductions"] as? [[String: Any]] {
            for d in arr {
                guard let pname = d["pantryItemName"] as? String else { continue }
                let pantryItem = pantryItems.first { $0.name.localizedCaseInsensitiveCompare(pname) == .orderedSame }
                let unit = d["unit"] as? String ?? "unit"
                let amount = (d["amount"] as? Double) ?? (d["amount"] as? Int).map { Double($0) } ?? 1
                let isFrac = d["isFractionalUnit"] as? Bool ?? (unit.contains("tbsp") || unit.contains("cup"))
                deductionItems.append(DeductionItem(
                    name: pantryItem?.name ?? pname,
                    unit: unit,
                    amount: amount,
                    pantryItemId: pantryItem?.id,
                    isFractionalUnit: isFrac
                ))
            }
        }

        return SuggestedRecipe(
            name: name,
            cookTime: cookTime,
            matchPercent: min(100, max(0, matchPercent)),
            emojiCover: emojiCover,
            ingredients: ingredients,
            steps: steps,
            deductionItems: deductionItems,
            substitutions: substitutions,
            tags: tags
        )
    }


    private static func formatRecipeIntro(recipes: [SuggestedRecipe]) -> String {
        if recipes.count == 1 {
            let r = recipes[0]
            var intro = "I found **\(r.name)** — a great match for what you have! Tap below for the full recipe."
            if !r.substitutions.isEmpty {
                intro += "\n\nSubstitutions: \(r.substitutions.prefix(2).joined(separator: "; "))"
            }
            return intro
        }
        return "I found \(recipes.count) recipes for you. Tap any card below for the full recipe."
    }

    private static func fallbackRecipeMessage() -> RecipeMessage {
        RecipeMessage(
            text: "I couldn't find a recipe right now. This might be a temporary connection or service issue—please try again in a moment.",
            sender: .assistant
        )
    }
}

enum RecipeDiscoveryError: LocalizedError {
    case parseFailed
    var errorDescription: String? { "Failed to parse recipe" }
}
