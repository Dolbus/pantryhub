//
//  SavedRecipeStore.swift
//  PantryHub
//
//  Shared state for saved recipes. Persists to Supabase user_saved_recipes.
//

import SwiftUI
import Supabase

@Observable
final class SavedRecipeStore {
    var recipes: [SavedRecipe] = []
    var isLoading = false
    private var userId: String?

    /// Reset all in-memory user state. Call on sign-out.
    @MainActor
    func clearAll() {
        recipes = []
        isLoading = false
        userId = nil
    }

    func load(userId: String) async {
        self.userId = userId
        guard let client = SupabaseService.client else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let rows: [SavedRecipeRow] = try await client
                .from("user_saved_recipes")
                .select("id, recipe_id, saved_at, source_tab, personal_notes, recipes(*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*))")
                .eq("user_id", value: userId)
                .eq("is_deleted", value: false)
                .order("saved_at", ascending: false)
                .execute()
                .value

            recipes = rows.compactMap(Self.mapRowToSavedRecipe)
            print("[SavedRecipeStore] Loaded \(recipes.count) saved recipes")
        } catch {
            print("[SavedRecipeStore] Load failed: \(error)")
        }
    }

    func add(from suggested: SuggestedRecipe, userId: String? = nil) async -> Bool {
        let uid = userId ?? self.userId
        guard let uid, let client = SupabaseService.client else { return false }

        guard !recipes.contains(where: { $0.id == suggested.id }) else { return true }

        do {
            try await RecipeInteractionService.makeRecipePermanent(recipeId: suggested.id)
        } catch {
            print("[SavedRecipeStore] Cannot save — makeRecipePermanent failed: \(error)")
            return false
        }

        let row = SavedRecipeInsertRow(
            user_id: uid,
            recipe_id: suggested.id,
            source_tab: nil,
            is_deleted: false,
            deleted_at: nil
        )
        do {
            try await client.from("user_saved_recipes").upsert(row, onConflict: "user_id,recipe_id").execute()
            await RecipeInteractionService.logSave(userId: uid, recipeId: suggested.id, recipeName: suggested.name)
            let saved = SavedRecipe(from: suggested)
            await MainActor.run {
                if !recipes.contains(where: { $0.id == saved.id }) {
                    recipes.append(saved)
                }
            }
            print("[SavedRecipeStore] Saved recipe: \(suggested.name)")
            return true
        } catch {
            print("[SavedRecipeStore] Save failed: \(error)")
            return false
        }
    }

    func remove(_ recipe: SavedRecipe) {
        guard let uid = userId, let client = SupabaseService.client else { return }
        recipes.removeAll { $0.id == recipe.id }
        Task {
            do {
                try await client.from("user_saved_recipes")
                    .update(SoftDeleteUpdate(is_deleted: true, deleted_at: ISO8601DateFormatter().string(from: Date())))
                    .eq("user_id", value: uid)
                    .eq("recipe_id", value: recipe.id)
                    .execute()
            } catch {
                print("[SavedRecipeStore] Remove failed: \(error)")
            }
        }
    }

    func contains(_ recipe: SuggestedRecipe) -> Bool {
        recipes.contains { $0.id == recipe.id || $0.name == recipe.name }
    }

    // MARK: - Row Mapping

    private static func mapRowToSavedRecipe(_ row: SavedRecipeRow) -> SavedRecipe? {
        guard let r = row.recipes else { return nil }

        let ingredients = r.recipe_ingredients
            .sorted { ($0.sort_order ?? 0) < ($1.sort_order ?? 0) }
            .map { RecipeIngredient(id: $0.id, name: $0.name, quantity: $0.quantity ?? "", pantryItemId: $0.pantry_item_id, substitution: $0.substitution) }

        let steps = r.recipe_steps
            .sorted { $0.step_number < $1.step_number }
            .map(\.content)

        let tags = r.recipe_tags.map(\.tag)

        let substitutions = r.recipe_substitutions
            .sorted { ($0.sort_order ?? 0) < ($1.sort_order ?? 0) }
            .map(\.substitution)

        let mealType = MealType(rawValue: r.meal_type ?? "Dinner") ?? .dinner

        return SavedRecipe(
            id: r.id,
            name: r.name,
            cookTime: r.cook_time ?? "30 min",
            servings: r.servings ?? 2,
            tags: tags,
            emojiCover: r.emoji_cover ?? "🍳",
            matchPercent: r.match_percent ?? 85,
            mealType: mealType,
            source: r.source ?? "ai_chat",
            ingredients: ingredients,
            steps: steps,
            substitutions: substitutions
        )
    }
}

// MARK: - Supabase DTOs

private struct SavedRecipeRow: Codable {
    let id: UUID
    let recipe_id: UUID
    let saved_at: Date?
    let source_tab: String?
    let personal_notes: String?
    let recipes: SavedRecipeJoinedRecipe?
}

private struct SavedRecipeJoinedRecipe: Codable {
    let id: UUID
    let name: String
    let cook_time: String?
    let servings: Int?
    let emoji_cover: String?
    let match_percent: Int?
    let image_url: String?
    let meal_type: String?
    let source: String?
    let description: String?
    let difficulty: String?
    let recipe_ingredients: [SavedIngredientRow]
    let recipe_steps: [SavedStepRow]
    let recipe_tags: [SavedTagRow]
    let recipe_substitutions: [SavedSubstitutionRow]
}

private struct SavedIngredientRow: Codable {
    let id: UUID
    let name: String
    let quantity: String?
    let pantry_item_id: UUID?
    let sort_order: Int?
    let substitution: String?
}

private struct SavedStepRow: Codable {
    let id: UUID
    let step_number: Int
    let content: String
}

private struct SavedTagRow: Codable {
    let recipe_id: UUID
    let tag: String
}

private struct SavedSubstitutionRow: Codable {
    let id: UUID
    let substitution: String
    let sort_order: Int?
}

private struct SavedRecipeInsertRow: Codable {
    let user_id: String
    let recipe_id: UUID
    let source_tab: String?
    let is_deleted: Bool
    let deleted_at: String?
}

private struct SoftDeleteUpdate: Codable {
    let is_deleted: Bool
    let deleted_at: String
}
