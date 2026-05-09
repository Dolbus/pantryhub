import { serve } from "https://deno.land/std@0.177.0/http/server.ts";

import {
  checkDailyRateLimit,
  convertIngredientAmount,
  corsHeaders,
  createAdminClient,
  fetchFallbackRecipes,
  fetchIngredientSubstitutions,
  fetchPantryMatchRecipes,
  fetchRecipeDetailsByIds,
  getUserIdFromJwt,
} from "../_shared/spoonacular.ts";

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const userId = await getUserIdFromJwt(req.headers.get("authorization"));
  if (!userId) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: { "Content-Type": "application/json", ...corsHeaders },
    });
  }

  const supabase = createAdminClient();
  const allowed = await checkDailyRateLimit(supabase, "spoonacular-tools");
  if (!allowed) {
    return new Response(
      JSON.stringify({ error: "Daily Spoonacular quota reached. Tools will reset tomorrow." }),
      { status: 429, headers: { "Content-Type": "application/json", ...corsHeaders } }
    );
  }

  try {
    const { action, payload = {} } = await req.json();

    switch (action) {
      case "normalize_pantry_items": {
        const pantryItems = Array.isArray(payload.pantry_items) ? payload.pantry_items : [];
        const normalizedItems = pantryItems.map((item: any) => ({
          pantry_item_id: item.id,
          original_name: item.name,
          canonical_name: String(item.name || "")
            .toLowerCase()
            .replace(/\d+\s*(oz|ml|g|lb)\b/g, "")
            .replace(/\s+/g, " ")
            .trim(),
          confidence: 0.8,
        }));
        return jsonResponse({ normalized_items: normalizedItems });
      }

      case "find_exact_pantry_recipe_candidates": {
        const normalizedIngredients = Array.isArray(payload.normalized_ingredients) ? payload.normalized_ingredients : [];
        const recipes = await fetchPantryMatchRecipes({
          ingredients: normalizedIngredients.join(","),
          number: payload.limit || 30,
          maxMissingIngredients: 0,
        });
        return jsonResponse({ candidates: recipes });
      }

      case "find_substitution_recipe_candidates": {
        const normalizedIngredients = Array.isArray(payload.normalized_ingredients) ? payload.normalized_ingredients : [];
        const recipes = await fetchPantryMatchRecipes({
          ingredients: normalizedIngredients.join(","),
          number: payload.limit || 40,
          maxMissingIngredients: payload.max_missing_ingredients || 1,
        });
        return jsonResponse({ candidates: recipes });
      }

      case "hydrate_recipe_details": {
        const ids = Array.isArray(payload.recipe_ids) ? payload.recipe_ids.map((id: unknown) => Number(id)).filter(Boolean) : [];
        const recipes = await fetchRecipeDetailsByIds(ids);
        return jsonResponse({ recipes });
      }

      case "find_missing_ingredient_substitutions": {
        const missingIngredients = Array.isArray(payload.missing_ingredients) ? payload.missing_ingredients : [];
        const substitutions = await Promise.all(
          missingIngredients.map(async (ingredient: string) => ({
            ingredient,
            substitute_options: await fetchIngredientSubstitutions(ingredient),
          }))
        );
        return jsonResponse({ substitutions });
      }

      case "convert_ingredient_amount": {
        const converted = await convertIngredientAmount(
          payload.ingredient_name,
          Number(payload.source_amount || 0),
          payload.source_unit || "",
          payload.target_unit || ""
        );
        return jsonResponse(converted);
      }

      case "find_low_confidence_fallback_candidates": {
        const normalizedIngredients = Array.isArray(payload.normalized_ingredients) ? payload.normalized_ingredients : [];
        const recipes = await fetchFallbackRecipes({
          ingredients: normalizedIngredients.join(","),
          mealType: payload.meal_type,
          number: payload.limit || 12,
          maxReadyTime: payload.max_ready_time,
          diet: payload.diet,
          intolerances: payload.intolerances,
        });
        return jsonResponse({ candidates: recipes });
      }

      default:
        return new Response(JSON.stringify({ error: "Unknown action" }), {
          status: 400,
          headers: { "Content-Type": "application/json", ...corsHeaders },
        });
    }
  } catch (error) {
    console.error("spoonacular-tools error:", error);
    return new Response(JSON.stringify({ error: (error as Error).message }), {
      status: 500,
      headers: { "Content-Type": "application/json", ...corsHeaders },
    });
  }
});

function jsonResponse(payload: unknown) {
  return new Response(JSON.stringify(payload), {
    status: 200,
    headers: { "Content-Type": "application/json", ...corsHeaders },
  });
}
