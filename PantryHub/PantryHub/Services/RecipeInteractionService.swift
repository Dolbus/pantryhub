import Foundation
import Supabase

enum RecipeInteractionService {

    // MARK: - Log Events

    static func logTap(userId: String, recipeId: UUID, recipeName: String) async {
        await log(userId: userId, recipeId: recipeId, recipeName: recipeName, type: .tap)
    }

    static func logSave(userId: String, recipeId: UUID, recipeName: String) async {
        await log(userId: userId, recipeId: recipeId, recipeName: recipeName, type: .save)
    }

    @discardableResult
    static func logCook(userId: String, recipeId: UUID, recipeName: String, emojiCover: String = "🍳", imageUrl: String? = nil, cookTime: String = "30 min") async -> UUID? {
        await log(userId: userId, recipeId: recipeId, recipeName: recipeName, type: .cook)
        return await insertCookedRecipe(userId: userId, recipeId: recipeId, recipeName: recipeName, emojiCover: emojiCover, imageUrl: imageUrl, cookTime: cookTime)
    }

    // MARK: - Fetch History

    static func fetchHistory(userId: String) async -> [RecipeInteraction] {
        guard let client = SupabaseService.client else { return [] }
        do {
            let rows: [InteractionRow] = try await client
                .from("recipe_interactions")
                .select()
                .eq("user_id", value: userId)
                .order("created_at", ascending: false)
                .limit(200)
                .execute()
                .value

            return rows.map {
                RecipeInteraction(
                    id: $0.id,
                    userId: $0.user_id,
                    recipeId: $0.recipe_id,
                    recipeName: $0.recipe_name,
                    interactionType: InteractionType(rawValue: $0.interaction_type) ?? .tap,
                    createdAt: $0.created_at ?? .now
                )
            }
        } catch {
            print("[RecipeInteractionService] Fetch history failed: \(error)")
            return []
        }
    }

    static func fetchRecentlyCooked(userId: String, limit: Int = 5) async -> [CookedRecipeEntry] {
        guard let client = SupabaseService.client else { return [] }
        do {
            let rows: [CookedRow] = try await client
                .from("cooked_recipes")
                .select()
                .eq("user_id", value: userId)
                .order("cooked_at", ascending: false)
                .limit(limit)
                .execute()
                .value

            return rows.map {
                CookedRecipeEntry(
                    id: $0.id,
                    userId: $0.user_id,
                    recipeId: $0.recipe_id,
                    recipeName: $0.recipe_name,
                    cookedAt: $0.cooked_at ?? .now,
                    emojiCover: $0.emoji_cover ?? "🍳",
                    imageUrl: $0.image_url,
                    cookTime: $0.cook_time ?? "30 min",
                    rating: $0.rating
                )
            }
        } catch {
            print("[RecipeInteractionService] Fetch cooked failed: \(error)")
            return []
        }
    }

    /// Summarize user preference history for Gemini prompt injection.
    static func preferenceSummary(from interactions: [RecipeInteraction]) -> String {
        guard interactions.count >= 5 else { return "" }

        let cooked = interactions.filter { $0.interactionType == .cook }
        let saved = interactions.filter { $0.interactionType == .save }
        let tapped = interactions.filter { $0.interactionType == .tap }

        var lines: [String] = []
        if !cooked.isEmpty {
            let names = cooked.prefix(5).map(\.recipeName).joined(separator: ", ")
            lines.append("Recently cooked: \(names)")
        }
        if !saved.isEmpty {
            let names = saved.prefix(5).map(\.recipeName).joined(separator: ", ")
            lines.append("Saved favorites: \(names)")
        }
        if !tapped.isEmpty {
            let names = tapped.prefix(5).map(\.recipeName).joined(separator: ", ")
            lines.append("Browsed: \(names)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Ensure Recipe Exists in DB

    @discardableResult
    static func ensureRecipeInDB(
        recipe: SuggestedRecipe,
        userId: String,
        source: String = "ai_chat",
        chatQuery: String? = nil
    ) async -> UUID {
        guard let client = SupabaseService.client else { return recipe.id }
        do {
            let row = RecipeUpsertRow(
                id: recipe.id,
                user_id: userId,
                name: recipe.name,
                cook_time: recipe.cookTime,
                servings: 2,
                emoji_cover: recipe.emojiCover,
                match_percent: recipe.matchPercent,
                image_url: recipe.imageUrl,
                meal_type: recipe.tags.first { MealType(rawValue: $0) != nil } ?? "Dinner",
                source: source,
                generated_date: RecipeFeedStore.dateString(for: .now),
                description: "",
                difficulty: recipe.difficulty,
                source_chat_query: chatQuery,
                expires_at: source == "ai_chat" ? Date().addingTimeInterval(14 * 24 * 60 * 60) : nil
            )
            try await client.from("recipes").upsert(row, onConflict: "id").execute()

            try await client.from("recipe_ingredients").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, ing) in recipe.ingredients.enumerated() {
                let ingRow = RecipeIngredientInsertRow(
                    recipe_id: recipe.id, name: ing.name,
                    quantity: ing.quantity, sort_order: i,
                    pantry_item_id: ing.pantryItemId,
                    substitution: ing.substitution
                )
                try await client.from("recipe_ingredients").insert(ingRow).execute()
            }

            try await client.from("recipe_steps").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, step) in recipe.steps.enumerated() {
                let stepRow = RecipeStepInsertRow(recipe_id: recipe.id, step_number: i + 1, content: step)
                try await client.from("recipe_steps").insert(stepRow).execute()
            }

            try await client.from("recipe_tags").delete().eq("recipe_id", value: recipe.id).execute()
            for tag in recipe.tags {
                let tagRow = RecipeTagInsertRow(recipe_id: recipe.id, tag: tag)
                try await client.from("recipe_tags").insert(tagRow).execute()
            }

            try await client.from("recipe_substitutions").delete().eq("recipe_id", value: recipe.id).execute()
            for (i, sub) in recipe.substitutions.enumerated() {
                let subRow = RecipeSubInsertRow(recipe_id: recipe.id, substitution: sub, sort_order: i)
                try await client.from("recipe_substitutions").insert(subRow).execute()
            }
        } catch {
            print("[RecipeInteractionService] ensureRecipeInDB failed: \(error)")
        }
        return recipe.id
    }

    /// Clears the expires_at on a recipe so it becomes permanent (e.g. after saving).
    /// Throws on failure so callers can decide whether to proceed.
    static func makeRecipePermanent(recipeId: UUID) async throws {
        guard let client = SupabaseService.client else {
            throw RecipePermanentError.noClient
        }
        let update = ExpiresAtNullUpdate()
        try await client.from("recipes")
            .update(update)
            .eq("id", value: recipeId)
            .execute()
    }

    enum RecipePermanentError: LocalizedError {
        case noClient
        var errorDescription: String? { "Database client unavailable" }
    }

    // MARK: - Private

    private static func log(userId: String, recipeId: UUID, recipeName: String, type: InteractionType) async {
        guard let client = SupabaseService.client else { return }
        let row = InteractionInsertRow(
            user_id: userId,
            recipe_id: recipeId,
            recipe_name: recipeName,
            interaction_type: type.rawValue
        )
        do {
            try await client.from("recipe_interactions").insert(row).execute()
        } catch {
            print("[RecipeInteractionService] Log \(type.rawValue) failed: \(error)")
        }
    }

    private static func insertCookedRecipe(userId: String, recipeId: UUID, recipeName: String, emojiCover: String, imageUrl: String?, cookTime: String) async -> UUID? {
        guard let client = SupabaseService.client else { return nil }
        let row = CookedInsertRow(
            user_id: userId,
            recipe_id: recipeId,
            recipe_name: recipeName,
            emoji_cover: emojiCover,
            image_url: imageUrl,
            cook_time: cookTime
        )
        do {
            let result: [CookedIdRow] = try await client
                .from("cooked_recipes")
                .insert(row)
                .select("id")
                .execute()
                .value
            return result.first?.id
        } catch {
            print("[RecipeInteractionService] Insert cooked failed: \(error)")
            return nil
        }
    }

    // MARK: - Rating

    static func updateRating(cookId: UUID, rating: Int) async {
        guard let client = SupabaseService.client else { return }
        do {
            try await client.from("cooked_recipes")
                .update(["rating": rating])
                .eq("id", value: cookId)
                .execute()
        } catch {
            print("[RecipeInteractionService] Update rating failed: \(error)")
        }
    }

    // MARK: - Deduction Log

    static func logDeductions(cookId: UUID, userId: String, items: [DeductionItem], pantryItems: [PantryItem]) async {
        guard let client = SupabaseService.client else { return }
        for item in items {
            guard item.unit != "to taste" else { continue }
            let pantryItem = pantryItems.first {
                if let pid = item.pantryItemId { return $0.id == pid }
                let nameLower = item.name.lowercased()
                return $0.name.lowercased().contains(nameLower) || nameLower.contains($0.name.lowercased())
            }
            let row = DeductionLogInsertRow(
                cook_id: cookId,
                user_id: userId,
                pantry_item_id: pantryItem?.id,
                product_name: pantryItem?.name ?? item.name,
                quantity_deducted: item.amount,
                unit: item.unit,
                item_expiry_date: pantryItem?.expiryDate
            )
            do {
                try await client.from("pantry_deduction_log").insert(row).execute()
            } catch {
                print("[RecipeInteractionService] Deduction log insert failed: \(error)")
            }
        }
    }
}

// MARK: - Supabase DTOs

private struct InteractionRow: Codable {
    let id: UUID
    let user_id: String
    let recipe_id: UUID
    let recipe_name: String
    let interaction_type: String
    let created_at: Date?
}

private struct InteractionInsertRow: Codable {
    let user_id: String
    let recipe_id: UUID
    let recipe_name: String
    let interaction_type: String
}

private struct CookedRow: Codable {
    let id: UUID
    let user_id: String
    let recipe_id: UUID
    let recipe_name: String
    let cooked_at: Date?
    let emoji_cover: String?
    let image_url: String?
    let cook_time: String?
    let rating: Int?
}

private struct CookedInsertRow: Codable {
    let user_id: String
    let recipe_id: UUID
    let recipe_name: String
    let emoji_cover: String
    let image_url: String?
    let cook_time: String
}

// MARK: - Recipe Upsert DTOs

private struct RecipeUpsertRow: Codable {
    let id: UUID
    let user_id: String
    let name: String
    let cook_time: String
    let servings: Int
    let emoji_cover: String
    let match_percent: Int
    let image_url: String?
    let meal_type: String
    let source: String
    let generated_date: String
    let description: String
    let difficulty: String
    let source_chat_query: String?
    let expires_at: Date?
}

private struct RecipeIngredientInsertRow: Codable {
    let recipe_id: UUID
    let name: String
    let quantity: String
    let sort_order: Int
    let pantry_item_id: UUID?
    let substitution: String?
}

private struct RecipeStepInsertRow: Codable {
    let recipe_id: UUID
    let step_number: Int
    let content: String
}

private struct RecipeTagInsertRow: Codable {
    let recipe_id: UUID
    let tag: String
}

private struct RecipeSubInsertRow: Codable {
    let recipe_id: UUID
    let substitution: String
    let sort_order: Int
}

private struct ExpiresAtNullUpdate: Codable {
    let expires_at: Date? = nil
}

private struct CookedIdRow: Codable {
    let id: UUID
}

private struct DeductionLogInsertRow: Codable {
    let cook_id: UUID
    let user_id: String
    let pantry_item_id: UUID?
    let product_name: String
    let quantity_deducted: Double
    let unit: String
    let item_expiry_date: Date?
}
