import Foundation
import Supabase

enum ChefChatService {
    private(set) static var history: [ChatTurn] = []
    private(set) static var currentSessionId: UUID?
    private static var currentUserId: String?

    static func reset() {
        if let sessionId = currentSessionId {
            Task { await endSession(sessionId) }
        }
        history = []
        currentSessionId = nil
        currentUserId = nil
    }

    static func configure(userId: String) {
        currentUserId = userId
    }

    // MARK: - Session Management

    private static func ensureSession() async {
        guard currentSessionId == nil, let userId = currentUserId, let client = SupabaseService.client else { return }
        do {
            let row = ChatSessionInsertRow(user_id: userId)
            let result: [ChatSessionIdRow] = try await client
                .from("chat_sessions")
                .insert(row)
                .select("id")
                .execute()
                .value
            currentSessionId = result.first?.id
            print("[ChefChatService] Created session: \(currentSessionId?.uuidString ?? "nil")")
        } catch {
            print("[ChefChatService] Create session failed: \(error)")
        }
    }

    private static func endSession(_ sessionId: UUID) async {
        guard let client = SupabaseService.client else { return }
        do {
            try await client.from("chat_sessions")
                .update(["ended_at": ISO8601DateFormatter().string(from: Date())])
                .eq("id", value: sessionId)
                .execute()
        } catch {
            print("[ChefChatService] End session failed: \(error)")
        }
    }

    private static func persistMessage(role: String, content: String) async {
        guard let sessionId = currentSessionId, let userId = currentUserId, let client = SupabaseService.client else { return }
        let row = ChatMessageInsertRow(session_id: sessionId, user_id: userId, role: role, content: content)
        do {
            try await client.from("chat_messages").insert(row).execute()
        } catch {
            print("[ChefChatService] Persist message failed: \(error)")
        }
    }

    private static func updateRecipesSuggested(_ recipeIds: [UUID]) async {
        guard let sessionId = currentSessionId, let client = SupabaseService.client else { return }
        do {
            let existing: [ChatSessionRecipesRow] = try await client
                .from("chat_sessions")
                .select("recipes_suggested")
                .eq("id", value: sessionId)
                .execute()
                .value
            var allIds = existing.first?.recipes_suggested ?? []
            allIds.append(contentsOf: recipeIds)
            try await client.from("chat_sessions")
                .update(["recipes_suggested": allIds.map(\.uuidString)])
                .eq("id", value: sessionId)
                .execute()
        } catch {
            print("[ChefChatService] Update recipes_suggested failed: \(error)")
        }
    }

    // MARK: - Load Open Session

    static func loadOpenSession(userId: String, pantryItems: [PantryItem]) async -> [RecipeMessage]? {
        currentUserId = userId
        guard let client = SupabaseService.client else { return nil }
        do {
            let sessions: [ChatSessionLoadRow] = try await client
                .from("chat_sessions")
                .select("id, recipes_suggested")
                .eq("user_id", value: userId)
                .is("ended_at", value: nil)
                .order("started_at", ascending: false)
                .limit(1)
                .execute()
                .value

            guard let session = sessions.first else { return nil }
            currentSessionId = session.id

            let messageRows: [ChatMessageLoadRow] = try await client
                .from("chat_messages")
                .select("role, content, created_at")
                .eq("session_id", value: session.id)
                .order("created_at", ascending: true)
                .execute()
                .value

            guard !messageRows.isEmpty else { return nil }

            var recipeMap: [UUID: SuggestedRecipe] = [:]
            if let suggestedIds = session.recipes_suggested, !suggestedIds.isEmpty {
                let recipeRows: [ChatRecipeJoinRow] = try await client
                    .from("recipes")
                    .select("*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*)")
                    .in("id", values: suggestedIds.map(\.uuidString))
                    .execute()
                    .value
                for r in recipeRows {
                    recipeMap[r.id] = mapToSuggestedRecipe(r, pantryItems: pantryItems)
                }
            }

            history = []
            var messages: [RecipeMessage] = []
            var recipesUsed: Set<UUID> = []

            for row in messageRows {
                let sender: MessageSender = row.role == "user" ? .user : .assistant
                history.append(ChatTurn(role: row.role == "user" ? "user" : "model", text: row.content))

                if sender == .assistant {
                    var attachedRecipes: [SuggestedRecipe] = []
                    for (id, recipe) in recipeMap where !recipesUsed.contains(id) {
                        if row.content.contains(recipe.name) {
                            attachedRecipes.append(recipe)
                            recipesUsed.insert(id)
                        }
                    }
                    let displayText = stripRecipeJSON(row.content)
                    messages.append(RecipeMessage(
                        text: displayText,
                        sender: .assistant,
                        suggestedRecipes: attachedRecipes.isEmpty ? nil : attachedRecipes
                    ))
                } else {
                    messages.append(RecipeMessage(text: row.content, sender: .user))
                }
            }

            print("[ChefChatService] Restored session \(session.id) with \(messages.count) messages")
            return messages
        } catch {
            print("[ChefChatService] Load open session failed: \(error)")
            return nil
        }
    }

    private static func stripRecipeJSON(_ text: String) -> String {
        var result = text
        if let start = result.range(of: "<<<RECIPES>>>"), let end = result.range(of: "<<<END_RECIPES>>>") {
            result = String(result[result.startIndex..<start.lowerBound]) + String(result[end.upperBound...])
        }
        if let start = result.range(of: "<<<CHECKLIST>>>"), let end = result.range(of: "<<<END_CHECKLIST>>>") {
            result = String(result[result.startIndex..<start.lowerBound]) + String(result[end.upperBound...])
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - System Prompt

    private static func systemPrompt(
        pantryItems: [PantryItem],
        allergens: [String] = [],
        dietaryPreferences: [String] = [],
        cookingSession: CookingSession? = nil
    ) -> String {
        let pantrySection: String
        if pantryItems.isEmpty {
            pantrySection = "The user's pantry is currently empty."
        } else {
            let items = pantryItems.map { item in
                let unitsDesc = item.units.enumerated()
                    .map { "unit \($0.offset + 1): \(Int($0.element.fullness * 100))% full" }
                    .joined(separator: ", ")
                return "- \(item.name) (\(item.brand), \(item.category.rawValue), \(item.location.rawValue), \(unitsDesc))"
            }.joined(separator: "\n")
            pantrySection = "User's pantry:\n\(items)"
        }

        var prompt = """
        You are a friendly, knowledgeable personal chef assistant in the PantryHub app. Your name is Chef. \
        You help users discover recipes, suggest ingredient substitutions, make meals healthier, log what they ate, and answer cooking questions.

        \(pantrySection)

        Capabilities:
        - Suggest recipes based on available pantry ingredients
        - Recommend substitutions (e.g. dairy-free, gluten-free alternatives)
        - Make existing recipes healthier, lighter, or adapted to dietary needs
        - Answer cooking technique questions, timing, temperatures
        - Help plan meals for the week

        Response format:
        - Be conversational, warm, and concise (2-4 sentences for simple answers)
        - When suggesting recipes, include a JSON block at the END of your response (after your conversational text) like:
        <<<RECIPES>>>
        {"recipes":[{"name":"Recipe Name","description":"One appetizing sentence, max 100 characters","cookTime":"25 min","difficulty":"EASY","mealType":"Dinner","emojiCover":"🍳","tags":["Dinner","Quick"],"ingredients":[{"name":"Refried Beans","pantryMatch":"Refried Beans Fat Free","quantity":"1 can"}],"steps":["Step 1","Step 2"],"substitutions":["Use X instead of Y"],"deductionItems":[{"name":"Refried Beans Fat Free","unit":"tbsp","amount":2,"isFractionalUnit":true}]}]}
        <<<END_RECIPES>>>
        - Always include description, difficulty, and mealType for every recipe suggestion
        - description: One appetizing sentence, max 100 characters
        - difficulty: "EASY", "MEDIUM", or "HARD"
        - mealType: "Breakfast", "Lunch", "Dinner", or "Snacks"
        - For each ingredient from the pantry: set "name" to a short culinary name and "pantryMatch" to the EXACT product name from the pantry list. For non-pantry ingredients, set "pantryMatch" to null.
        - deductionItems[].name MUST match exact item names from the pantry list
        - For deductionItems use units: tbsp, cup, fillet, unit, slices, tsp, oz, clove, piece, serving
        - isFractionalUnit: true for tbsp/cup/tsp, false for unit/fillet/piece
        - Only include deductionItems for items actually in the pantry
        - Steps must explicitly mention when to add salt, pepper, spices, herbs, or condiments — do not omit seasoning steps
        - Do NOT include "matchPercent" — the app computes it
        - If no recipe suggestion is needed, just respond conversationally without the JSON block
        """

        if !allergens.isEmpty {
            prompt += "\n\nALLERGENS (HARD BLOCK): The user is allergic to: \(allergens.joined(separator: ", ")). Do NOT suggest ANY recipe containing these ingredients in any form. This is a safety requirement."
        }

        if !dietaryPreferences.isEmpty {
            prompt += "\n\nDIETARY PREFERENCES: The user follows: \(dietaryPreferences.joined(separator: ", ")). All recipe suggestions MUST comply with these restrictions."
        }

        if let session = cookingSession {
            prompt += """


            COOKING MODE — \(session.contextSummary)

            You can update the user's cooking checklist by including a <<<CHECKLIST>>> block at the END of your response (after any text). Supported actions:
            - Mark a step done:   {"action":"complete","stepIndex":0}
            - Unmark a step:      {"action":"uncheck","stepIndex":0}
            - Add a new step:     {"action":"add_step","stepText":"New step description"}

            You may include multiple actions in one block as a JSON array. Only use this when the user explicitly asks you to update, check off, or add steps. stepIndex is 0-based.

            Example:
            <<<CHECKLIST>>>
            [{"action":"complete","stepIndex":1},{"action":"add_step","stepText":"Let rest for 5 minutes before serving"}]
            <<<END_CHECKLIST>>>

            Do NOT include a <<<CHECKLIST>>> block unless checklist changes are needed.
            """
        }

        return prompt
    }

    // MARK: - Checklist Action Parser

    private static func parseChecklistActions(_ text: String) -> [ChecklistAction]? {
        guard let start = text.range(of: "<<<CHECKLIST>>>"),
              let end = text.range(of: "<<<END_CHECKLIST>>>") else { return nil }

        let jsonString = String(text[start.upperBound..<end.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let data = jsonString.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }

        return array.compactMap { dict -> ChecklistAction? in
            guard let actionStr = dict["action"] as? String,
                  let type = ChecklistActionType(rawValue: actionStr) else { return nil }
            let stepIndex = dict["stepIndex"] as? Int
            let stepText = dict["stepText"] as? String
            return ChecklistAction(type: type, stepIndex: stepIndex, stepText: stepText)
        }
    }

    // MARK: - Send Message

    static func send(
        text: String,
        pantryItems: [PantryItem],
        allergens: [String] = [],
        dietaryPreferences: [String] = [],
        cookingSession: CookingSession? = nil
    ) async throws -> RecipeMessage {
        await ensureSession()

        history.append(ChatTurn(role: "user", text: text))
        await persistMessage(role: "user", content: text)

        let system = systemPrompt(
            pantryItems: pantryItems,
            allergens: allergens,
            dietaryPreferences: dietaryPreferences,
            cookingSession: cookingSession
        )
        let responseText = try await GeminiService.generateChat(messages: history, systemInstruction: system)

        history.append(ChatTurn(role: "model", text: responseText))
        await persistMessage(role: "assistant", content: responseText)

        var message = parseResponse(responseText, pantryItems: pantryItems)
        message.checklistActions = parseChecklistActions(responseText)

        if let recipes = message.suggestedRecipes, !recipes.isEmpty, let userId = currentUserId {
            let ids = recipes.map(\.id)
            for recipe in recipes {
                await RecipeInteractionService.ensureRecipeInDB(
                    recipe: recipe, userId: userId, source: "ai_chat", chatQuery: text
                )
            }
            await updateRecipesSuggested(ids)
        }

        return message
    }

    /// Send a message with image analysis context embedded.
    static func sendWithImageContext(
        userMessage: String,
        detectedIngredients: [ScanResult],
        pantryItems: [PantryItem],
        allergens: [String] = [],
        dietaryPreferences: [String] = []
    ) async throws -> RecipeMessage {
        let ingredientList = detectedIngredients
            .map { "\($0.productName) (\($0.category.rawValue), \(Int($0.confidence * 100))% confidence)" }
            .joined(separator: ", ")

        let contextMessage = """
        \(userMessage)

        [Image analysis detected these ingredients: \(ingredientList)]
        """

        return try await send(text: contextMessage, pantryItems: pantryItems, allergens: allergens, dietaryPreferences: dietaryPreferences)
    }

    // MARK: - Response Parsing

    private static func parseResponse(_ text: String, pantryItems: [PantryItem]) -> RecipeMessage {
        if let recipeRange = text.range(of: "<<<RECIPES>>>"),
           let endRange = text.range(of: "<<<END_RECIPES>>>") {
            let conversational = String(text[text.startIndex..<recipeRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let jsonPart = String(text[recipeRange.upperBound..<endRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if let recipes = parseRecipeJSON(jsonPart, pantryItems: pantryItems), !recipes.isEmpty {
                let intro = conversational.isEmpty
                    ? formatRecipeIntro(recipes: recipes)
                    : conversational
                return RecipeMessage(
                    text: intro,
                    sender: .assistant,
                    suggestedRecipes: recipes
                )
            }
        }

        let cleanText = text
            .replacingOccurrences(of: "<<<RECIPES>>>", with: "")
            .replacingOccurrences(of: "<<<END_RECIPES>>>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let jsonStart = cleanText.range(of: "{\"recipes\""),
           let recipes = tryExtractInlineRecipes(from: cleanText, startingAt: jsonStart, pantryItems: pantryItems) {
            let conversational = String(cleanText[cleanText.startIndex..<jsonStart.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let intro = conversational.isEmpty
                ? formatRecipeIntro(recipes: recipes)
                : conversational
            return RecipeMessage(text: intro, sender: .assistant, suggestedRecipes: recipes)
        }

        return RecipeMessage(text: cleanText, sender: .assistant)
    }

    private static func tryExtractInlineRecipes(
        from text: String,
        startingAt range: Range<String.Index>,
        pantryItems: [PantryItem]
    ) -> [SuggestedRecipe]? {
        let jsonCandidate = String(text[range.lowerBound...])
        let extracted = JSONExtractor.extract(from: jsonCandidate)
        return parseRecipeJSON(extracted, pantryItems: pantryItems)
    }

    private static func parseRecipeJSON(_ jsonText: String, pantryItems: [PantryItem]) -> [SuggestedRecipe]? {
        let clean = JSONExtractor.extract(from: jsonText)
        guard let data = clean.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let recipesArray = json["recipes"] as? [[String: Any]] else {
            return nil
        }
        var results: [SuggestedRecipe] = []
        for obj in recipesArray {
            if var recipe = parseSingleRecipe(from: obj, pantryItems: pantryItems) {
                if !pantryItems.isEmpty {
                    recipe.matchPercent = Int(RecipeScoringEngine.trueMatchPercent(
                        ingredients: recipe.ingredients, pantryItems: pantryItems
                    ))
                }
                results.append(recipe)
            }
        }
        return results.isEmpty ? nil : results
    }

    private static func parseSingleRecipe(from json: [String: Any], pantryItems: [PantryItem]) -> SuggestedRecipe? {
        guard let name = json["name"] as? String else { return nil }

        let cookTime = json["cookTime"] as? String ?? "30 min"
        let matchPercent = (json["matchPercent"] as? Int)
            ?? (json["matchPercent"] as? Double).map { Int($0) }
            ?? 0
        let emojiCover = json["emojiCover"] as? String ?? "🍳"
        let tags = json["tags"] as? [String] ?? []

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
                ingredients.append(RecipeIngredient(name: iname, quantity: qty, pantryItemId: pid))
            }
        }
        guard !ingredients.isEmpty else { return nil }

        let steps = json["steps"] as? [String] ?? []
        let substitutions = json["substitutions"] as? [String] ?? []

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
                let amount = (d["amount"] as? Double)
                    ?? (d["amount"] as? Int).map { Double($0) }
                    ?? 1
                let isFrac = d["isFractionalUnit"] as? Bool
                    ?? (unit.contains("tbsp") || unit.contains("cup") || unit.contains("tsp"))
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
        return "I found \(recipes.count) recipes for you! Tap any card below for the full recipe."
    }

    // MARK: - Session Reload Helpers

    private static func mapToSuggestedRecipe(_ row: ChatRecipeJoinRow, pantryItems: [PantryItem]) -> SuggestedRecipe {
        let ingredients = row.recipe_ingredients
            .sorted { ($0.sort_order ?? 0) < ($1.sort_order ?? 0) }
            .map { RecipeIngredient(id: $0.id, name: $0.name, quantity: $0.quantity ?? "", pantryItemId: $0.pantry_item_id, substitution: $0.substitution) }

        let steps = row.recipe_steps
            .sorted { $0.step_number < $1.step_number }
            .map(\.content)

        let tags = row.recipe_tags.map(\.tag)
        let substitutions = row.recipe_substitutions
            .sorted { ($0.sort_order ?? 0) < ($1.sort_order ?? 0) }
            .map(\.substitution)

        return SuggestedRecipe(
            id: row.id,
            name: row.name,
            cookTime: row.cook_time ?? "30 min",
            matchPercent: row.match_percent ?? 85,
            emojiCover: row.emoji_cover ?? "🍳",
            ingredients: ingredients,
            steps: steps,
            substitutions: substitutions,
            tags: tags
        )
    }
}

// MARK: - Supabase DTOs

private struct ChatSessionInsertRow: Codable {
    let user_id: String
}

private struct ChatSessionIdRow: Codable {
    let id: UUID
}

private struct ChatMessageInsertRow: Codable {
    let session_id: UUID
    let user_id: String
    let role: String
    let content: String
}

private struct ChatSessionLoadRow: Codable {
    let id: UUID
    let recipes_suggested: [UUID]?
}

private struct ChatMessageLoadRow: Codable {
    let role: String
    let content: String
    let created_at: Date?
}

private struct ChatSessionRecipesRow: Codable {
    let recipes_suggested: [UUID]?
}

private struct ChatRecipeJoinRow: Codable {
    let id: UUID
    let name: String
    let cook_time: String?
    let emoji_cover: String?
    let match_percent: Int?
    let recipe_ingredients: [ChatIngredientRow]
    let recipe_steps: [ChatStepRow]
    let recipe_tags: [ChatTagRow]
    let recipe_substitutions: [ChatSubRow]
}

private struct ChatIngredientRow: Codable {
    let id: UUID
    let name: String
    let quantity: String?
    let pantry_item_id: UUID?
    let sort_order: Int?
    let substitution: String?
}

private struct ChatStepRow: Codable {
    let id: UUID
    let step_number: Int
    let content: String
}

private struct ChatTagRow: Codable {
    let recipe_id: UUID
    let tag: String
}

private struct ChatSubRow: Codable {
    let id: UUID
    let substitution: String
    let sort_order: Int?
}
