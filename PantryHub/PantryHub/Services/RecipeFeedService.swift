import Foundation

enum RecipeFeedService {

    // MARK: - Primary: Gemini AI Recipe Generation

    /// Generates finalized Breakfast/Lunch/Dinner recipes via the Gemini-powered pipeline.
    static func generateDailyFeed(
        pantryItems: [PantryItem],
        preferences: UserPreferences = UserPreferences(),
        mood: Mood = .normal,
        interactionSummary: String = "",
        signals: RecommendationSignals = .empty
    ) async throws -> [FeedRecipe] {
        guard !pantryItems.isEmpty else { return [] }
        _ = interactionSummary

        let feedRecipes = await DailySectionGenerationService.generateDailySections(
            pantryItems: pantryItems,
            preferences: preferences,
            mood: mood,
            signals: signals
        )
        print("[RecipeFeed] Pipeline returned \(feedRecipes.count) recipes for mood=\(mood.rawValue)")
        return feedRecipes
    }

    // MARK: - Prompt Helpers (shared with pipeline and recommended services)

    static func timeOfDayLabel(_ hour: Int) -> String {
        switch hour {
        case 5..<12:  return "morning"
        case 12..<17: return "afternoon"
        case 17..<21: return "evening"
        default:       return "night"
        }
    }

    static func buildPantryMarkdown(items: [PantryItem]) -> String {
        let grouped = Dictionary(grouping: items) { $0.category }
        let order: [ItemCategory] = [.dairy, .meat, .seafood, .produce, .bakery, .beverages, .snacks, .leftovers, .other]
        var lines: [String] = []
        for cat in order {
            guard let catItems = grouped[cat], !catItems.isEmpty else { continue }
            lines.append("## \(cat.rawValue)")
            for item in catItems {
                let unitsDesc = item.units.enumerated().map {
                    "unit \($0.offset + 1): \(Int($0.element.fullness * 100))% full"
                }.joined(separator: ", ")
                let loc = (item.location != .shelf && item.location != .unassigned) ? ", \(item.location.rawValue)" : ""
                var expiryNote = ""
                if let expiry = item.expiryDate {
                    let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 999
                    if days <= 0 { expiryNote = " [EXPIRED]" }
                    else if days <= 2 { expiryNote = " [EXPIRES IN \(days) DAY(S) — USE FIRST]" }
                    else if days <= 5 { expiryNote = " [expires in \(days) days]" }
                }
                lines.append("- \(item.name) (\(item.units.count) unit(s), \(unitsDesc)\(loc))\(expiryNote)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .long
        return f.string(from: date)
    }

    static func parseRecipes(from jsonText: String, pantryItems: [PantryItem]) throws -> [FeedRecipe] {
        let clean = JSONExtractor.extract(from: jsonText)

        guard let data = clean.data(using: .utf8) else {
            print("[RecipeFeed] PARSE FAILED — could not convert to UTF-8 data")
            throw RecipeFeedError.parseFailed
        }

        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: data)
        } catch {
            print("[RecipeFeed] JSON DECODE ERROR: \(error)")
            throw RecipeFeedError.parseFailed
        }

        guard let json = jsonObject as? [String: Any],
              let recipesArray = json["recipes"] as? [[String: Any]] else {
            throw RecipeFeedError.parseFailed
        }

        var results: [FeedRecipe] = []
        let today = Date.now
        for obj in recipesArray {
            if let recipe = parseSingle(obj, pantryItems: pantryItems, date: today) {
                results.append(recipe)
            }
        }
        print("[RecipeFeed] Successfully parsed \(results.count) recipes from \(recipesArray.count) entries")
        return results
    }

    static func parseSingle(_ json: [String: Any], pantryItems: [PantryItem], date: Date) -> FeedRecipe? {
        guard let name = json["name"] as? String else { return nil }

        let cookTime = json["cookTime"] as? String ?? "30 min"
        let matchPercent = (json["matchPercent"] as? Int)
            ?? (json["matchPercent"] as? Double).map { Int($0) } ?? 0
        let emojiCover = json["emojiCover"] as? String ?? "🍳"
        let description = json["description"] as? String ?? ""
        let difficulty = json["difficulty"] as? String ?? "EASY"
        let mealTypeStr = json["mealType"] as? String ?? "Dinner"
        let mealType = MealType(rawValue: mealTypeStr) ?? .dinner

        var tags: [String] = []
        if let arr = json["tags"] as? [String] { tags = arr }

        var ingredients: [RecipeIngredient] = []
        if let arr = json["ingredients"] as? [[String: Any]] {
            for ing in arr {
                let iname = ing["name"] as? String ?? ""
                let qty = ing["quantity"] as? String ?? ""
                let pantryMatchName = ing["pantryMatch"] as? String
                let pid: UUID? = if let pm = pantryMatchName, !pm.isEmpty {
                    PantryMatcher.resolveId(name: pm, pantryItems: pantryItems)
                        ?? PantryMatcher.resolveId(name: iname, pantryItems: pantryItems)
                } else {
                    PantryMatcher.resolveId(name: iname, pantryItems: pantryItems)
                }
                let sub = ing["substitution"] as? String
                ingredients.append(RecipeIngredient(name: iname, quantity: qty, pantryItemId: pid, substitution: sub))
            }
        }
        guard !ingredients.isEmpty else { return nil }

        var steps: [String] = []
        if let arr = json["steps"] as? [String] { steps = arr }

        var substitutions: [String] = []
        if let arr = json["substitutions"] as? [String] { substitutions = arr }

        var deductionItems: [DeductionItem] = []
        let deductionArray = json["deductionItems"] as? [[String: Any]]
            ?? json["deductions"] as? [[String: Any]]
        if let arr = deductionArray {
            for d in arr {
                guard let pname = (d["name"] as? String) ?? (d["pantryItemName"] as? String) else { continue }
                let pantryItem = pantryItems.first {
                    $0.name.localizedCaseInsensitiveCompare(pname) == .orderedSame
                }
                let unit = d["unit"] as? String ?? "unit"
                let amount = (d["amount"] as? Double) ?? (d["amount"] as? Int).map { Double($0) } ?? 1
                let isFrac = d["isFractionalUnit"] as? Bool ?? (unit.contains("tbsp") || unit.contains("cup"))
                deductionItems.append(DeductionItem(
                    name: pantryItem?.name ?? pname,
                    unit: unit, amount: amount,
                    pantryItemId: pantryItem?.id,
                    isFractionalUnit: isFrac
                ))
            }
        }

        let imageSearchQuery = json["imageSearchQuery"] as? String

        var recipe = FeedRecipe(
            name: name, cookTime: cookTime,
            matchPercent: min(100, max(0, matchPercent)),
            emojiCover: emojiCover, mealType: mealType,
            source: .aiDaily, generatedDate: date,
            description: description, difficulty: difficulty,
            ingredients: ingredients, steps: steps,
            deductionItems: deductionItems,
            substitutions: substitutions, tags: tags
        )
        recipe.imageSearchQuery = imageSearchQuery
        return recipe
    }
}

enum RecipeFeedError: LocalizedError {
    case parseFailed
    var errorDescription: String? { "Failed to parse recipe feed" }
}
