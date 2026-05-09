import SwiftUI
import Supabase

@Observable
final class MyKitchenStore {
    var recentlyCooked: [CookedRecipeEntry] = []
    var savedRecipes: [SavedRecipe] = []
    var monthCookCount: Int = 0
    var totalCookCount: Int = 0
    var isLoading = false

    private var loadedUserId: String?

    /// Reset all in-memory user state. Call on sign-out.
    @MainActor
    func clearAll() {
        recentlyCooked = []
        savedRecipes = []
        monthCookCount = 0
        totalCookCount = 0
        isLoading = false
        loadedUserId = nil
    }

    // MARK: - Load All Sections

    func load(userId: String) async {
        loadedUserId = userId
        guard let client = SupabaseService.client else { return }

        isLoading = true
        defer { isLoading = false }

        async let cookedTask = fetchRecentlyCooked(client: client, userId: userId)
        async let savedTask = fetchSavedRecipes(client: client, userId: userId)
        async let countTask = fetchMonthCookCount(client: client, userId: userId)
        async let totalTask = fetchTotalCookCount(client: client, userId: userId)

        let (cooked, saved, count, total) = await (cookedTask, savedTask, countTask, totalTask)

        recentlyCooked = cooked
        savedRecipes = saved
        monthCookCount = count
        totalCookCount = total
    }

    // MARK: - Fetch Full Recipe (for cooked-recipe card taps)

    func fetchFullRecipe(recipeId: UUID) async -> SuggestedRecipe? {
        guard let client = SupabaseService.client else { return nil }
        do {
            let rows: [KitchenRecipeRow] = try await client
                .from("recipes")
                .select("*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*)")
                .eq("id", value: recipeId)
                .limit(1)
                .execute()
                .value

            guard let r = rows.first else { return nil }
            return mapToSuggestedRecipe(r)
        } catch {
            print("[MyKitchenStore] fetchFullRecipe failed: \(error)")
            return nil
        }
    }

    // MARK: - Search

    func searchResults(query: String, in list: SearchScope = .all) -> (cooked: [CookedRecipeEntry], saved: [SavedRecipe]) {
        guard !query.isEmpty else { return ([], []) }
        let q = query.lowercased()

        let matchedCooked = recentlyCooked.filter { $0.recipeName.lowercased().contains(q) }
        let matchedSaved = savedRecipes.filter {
            $0.name.lowercased().contains(q) || $0.tags.contains { $0.lowercased().contains(q) }
        }
        return (matchedCooked, matchedSaved)
    }

    enum SearchScope { case all }

    // MARK: - Private Fetchers

    private func fetchRecentlyCooked(client: SupabaseClient, userId: String) async -> [CookedRecipeEntry] {
        do {
            let rows: [KitchenCookedRow] = try await client
                .from("cooked_recipes")
                .select()
                .eq("user_id", value: userId)
                .order("cooked_at", ascending: false)
                .limit(10)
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
            print("[MyKitchenStore] fetchRecentlyCooked failed: \(error)")
            return []
        }
    }

    private func fetchSavedRecipes(client: SupabaseClient, userId: String) async -> [SavedRecipe] {
        do {
            let rows: [KitchenSavedRow] = try await client
                .from("user_saved_recipes")
                .select("id, recipe_id, saved_at, source_tab, personal_notes, recipes(*, recipe_ingredients(*), recipe_steps(*), recipe_tags(*), recipe_substitutions(*))")
                .eq("user_id", value: userId)
                .eq("is_deleted", value: false)
                .order("saved_at", ascending: false)
                .execute()
                .value

            return rows.compactMap { row -> SavedRecipe? in
                guard let r = row.recipes else { return nil }
                return mapToSavedRecipe(r)
            }
        } catch {
            print("[MyKitchenStore] fetchSavedRecipes failed: \(error)")
            return []
        }
    }

    private func fetchMonthCookCount(client: SupabaseClient, userId: String) async -> Int {
        let cal = Calendar.current
        let startOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: .now)) ?? .now
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        do {
            let rows: [KitchenCookedIdRow] = try await client
                .from("cooked_recipes")
                .select("id")
                .eq("user_id", value: userId)
                .gte("cooked_at", value: iso.string(from: startOfMonth))
                .execute()
                .value
            return rows.count
        } catch {
            print("[MyKitchenStore] fetchMonthCookCount failed: \(error)")
            return 0
        }
    }

    private func fetchTotalCookCount(client: SupabaseClient, userId: String) async -> Int {
        do {
            let rows: [KitchenCookedIdRow] = try await client
                .from("cooked_recipes")
                .select("id")
                .eq("user_id", value: userId)
                .execute()
                .value
            return rows.count
        } catch {
            print("[MyKitchenStore] fetchTotalCookCount failed: \(error)")
            return 0
        }
    }

    // MARK: - Row Mapping

    private func mapToSuggestedRecipe(_ r: KitchenRecipeRow) -> SuggestedRecipe {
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

        return SuggestedRecipe(
            id: r.id,
            name: r.name,
            cookTime: r.cook_time ?? "30 min",
            matchPercent: r.match_percent ?? 85,
            emojiCover: r.emoji_cover ?? "🍳",
            imageUrl: r.image_url,
            difficulty: r.difficulty ?? "Easy",
            source: r.source ?? "ai_chat",
            ingredients: ingredients,
            steps: steps,
            substitutions: substitutions,
            tags: tags
        )
    }

    private func mapToSavedRecipe(_ r: KitchenRecipeRow) -> SavedRecipe {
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

private struct KitchenCookedRow: Codable {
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

private struct KitchenCookedIdRow: Codable {
    let id: UUID
}

private struct KitchenSavedRow: Codable {
    let id: UUID
    let recipe_id: UUID
    let saved_at: Date?
    let source_tab: String?
    let personal_notes: String?
    let recipes: KitchenRecipeRow?
}

private struct KitchenRecipeRow: Codable {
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
    let recipe_ingredients: [KitchenIngredientRow]
    let recipe_steps: [KitchenStepRow]
    let recipe_tags: [KitchenTagRow]
    let recipe_substitutions: [KitchenSubstitutionRow]
}

private struct KitchenIngredientRow: Codable {
    let id: UUID
    let name: String
    let quantity: String?
    let pantry_item_id: UUID?
    let sort_order: Int?
    let substitution: String?
}

private struct KitchenStepRow: Codable {
    let id: UUID
    let step_number: Int
    let content: String
}

private struct KitchenTagRow: Codable {
    let recipe_id: UUID
    let tag: String
}

private struct KitchenSubstitutionRow: Codable {
    let id: UUID
    let substitution: String
    let sort_order: Int?
}
