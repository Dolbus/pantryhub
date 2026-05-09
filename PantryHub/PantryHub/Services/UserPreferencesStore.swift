import SwiftUI
import Supabase

@Observable
final class UserPreferencesStore {
    var preferences = UserPreferences()
    var preferenceItems: [UserPreferenceItem] = []
    var isLoading = false
    var error: String?

    /// Reset all in-memory user state. Call on sign-out.
    @MainActor
    func clearAll() {
        preferences = UserPreferences()
        preferenceItems = []
        isLoading = false
        error = nil
    }

    // MARK: - Load both preference sources

    func load(userId: String) async {
        guard let client = SupabaseService.client else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            async let prefsTask: [UserPreferencesRow] = client
                .from("user_preferences")
                .select()
                .eq("user_id", value: userId)
                .execute()
                .value

            async let itemsTask: [UserPreferenceItemRow] = client
                .from("user_preference_items")
                .select()
                .eq("user_id", value: userId)
                .execute()
                .value

            let prefsRows = try await prefsTask
            if let row = prefsRows.first {
                preferences.allergens = row.allergens ?? []
                preferences.dietaryPreferences = row.dietary_preferences ?? []
            }

            let itemRows = (try? await itemsTask) ?? []
            preferenceItems = itemRows.map {
                UserPreferenceItem(
                    id: $0.id,
                    userId: $0.user_id,
                    preferenceValue: $0.preference_value,
                    constraintType: $0.constraint_type ?? "",
                    severity: $0.severity ?? "",
                    addedVia: $0.added_via ?? "onboarding"
                )
            }
        } catch {
            self.error = error.localizedDescription
            print("[UserPreferencesStore] Load failed: \(error)")
        }
    }

    // MARK: - Merged hard-block list (bridges both tables)

    func mergedHardBlockIngredients() -> Set<String> {
        var blocked = Set(preferences.allergens.map { $0.lowercased() })

        for item in preferenceItems where item.isHardBlock {
            let types = ["allergen", "ingredient_hate"]
            if types.contains(item.constraintType) {
                blocked.insert(item.preferenceValue.lowercased())
            }
        }
        return blocked
    }

    func softAvoidIngredients() -> Set<String> {
        Set(
            preferenceItems
                .filter { $0.isSoftAvoid && $0.constraintType == "ingredient_hate" }
                .map { $0.preferenceValue.lowercased() }
        )
    }

    // MARK: - Save (existing table only)

    func save(userId: String) async {
        guard let client = SupabaseService.client else { return }

        let row = UserPreferencesInsertRow(
            user_id: userId,
            allergens: preferences.allergens,
            dietary_preferences: preferences.dietaryPreferences
        )

        do {
            try await client
                .from("user_preferences")
                .upsert(row, onConflict: "user_id")
                .execute()
            error = nil
        } catch {
            self.error = error.localizedDescription
            print("[UserPreferencesStore] Save failed: \(error)")
        }
    }

    func toggleAllergen(_ allergen: String) {
        if preferences.allergens.contains(allergen) {
            preferences.allergens.removeAll { $0 == allergen }
        } else {
            preferences.allergens.append(allergen)
        }
    }

    func toggleDietary(_ dietary: String) {
        if preferences.dietaryPreferences.contains(dietary) {
            preferences.dietaryPreferences.removeAll { $0 == dietary }
        } else {
            preferences.dietaryPreferences.append(dietary)
        }
    }

    func addCustomAllergen(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !preferences.allergens.contains(trimmed) else { return }
        preferences.allergens.append(trimmed)
    }
}

// MARK: - Supabase DTOs

private struct UserPreferencesRow: Codable {
    let user_id: String
    let allergens: [String]?
    let dietary_preferences: [String]?
}

private struct UserPreferencesInsertRow: Codable {
    let user_id: String
    let allergens: [String]
    let dietary_preferences: [String]
}

private struct UserPreferenceItemRow: Codable {
    let id: UUID
    let user_id: String
    let preference_value: String
    let constraint_type: String?
    let severity: String?
    let added_via: String?
}
