import { serve } from "https://deno.land/std@0.177.0/http/server.ts";

import {
  checkDailyRateLimit,
  corsHeaders,
  createAdminClient,
  fetchFallbackRecipes,
  fetchPantryMatchRecipes,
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
  const allowed = await checkDailyRateLimit(supabase, "spoonacular-recipes");
  if (!allowed) {
    return new Response(
      JSON.stringify({ error: "Daily Spoonacular quota reached. Recipes will refresh tomorrow." }),
      { status: 429, headers: { "Content-Type": "application/json", ...corsHeaders } }
    );
  }

  try {
    const body = await req.json();
    const {
      ingredients = "",
      maxReadyTime,
      diet,
      intolerances,
      mealType,
      number = 15,
      mode = "fallback",
      maxMissingIngredients = 1,
    } = body;

    console.log(`[spoonacular-recipes] mode=${mode} ingredients=${(ingredients as string).substring(0, 100)} number=${number} maxReadyTime=${maxReadyTime} mealType=${mealType}`);

    const results = (mode === "exact" || mode === "substitution")
      ? await fetchPantryMatchRecipes({
          ingredients,
          maxReadyTime,
          diet,
          intolerances,
          number,
        })
      : await fetchFallbackRecipes({
          ingredients,
          maxReadyTime,
          diet,
          intolerances,
          number,
          mealType,
        });

    console.log(`[spoonacular-recipes] returning ${results.length} results for mode=${mode}`);
    return new Response(
      JSON.stringify({ results, totalResults: results.length }),
      { status: 200, headers: { "Content-Type": "application/json", ...corsHeaders } }
    );
  } catch (error) {
    console.error("[spoonacular-recipes] ERROR:", (error as Error).message, (error as Error).stack);
    return new Response(
      JSON.stringify({ results: [], totalResults: 0, error: (error as Error).message }),
      { status: 200, headers: { "Content-Type": "application/json", ...corsHeaders } }
    );
  }
});
