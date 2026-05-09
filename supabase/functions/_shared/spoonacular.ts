import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { verifiedUserIdFromAuthHeader } from "./clerkAuth.ts";

export const SPOONACULAR_API_KEY = Deno.env.get("SPOONACULAR_API_KEY")!;
export const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
export const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
export const SPOONACULAR_BASE = "https://api.spoonacular.com";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST,OPTIONS",
  "Access-Control-Allow-Headers": "authorization, content-type",
};

const DAILY_QUOTA_LIMIT = 12;

export async function getUserIdFromJwt(authHeader: string | null): Promise<string | null> {
  return verifiedUserIdFromAuthHeader(authHeader);
}

export function createAdminClient() {
  return createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
}

export async function checkDailyRateLimit(
  supabase: ReturnType<typeof createAdminClient>,
  endpoint: string
): Promise<boolean> {
  const todayStart = new Date();
  todayStart.setHours(0, 0, 0, 0);
  const windowStr = todayStart.toISOString();

  const { data } = await supabase
    .from("api_rate_limits")
    .select("request_count")
    .eq("user_id", "global")
    .eq("endpoint", endpoint)
    .eq("window_start", windowStr)
    .single();

  if (data && data.request_count >= DAILY_QUOTA_LIMIT) {
    return false;
  }

  await supabase.from("api_rate_limits").upsert(
    {
      user_id: "global",
      endpoint,
      window_start: windowStr,
      request_count: (data?.request_count ?? 0) + 1,
    },
    { onConflict: "user_id,endpoint,window_start" }
  );

  return true;
}

export type SpoonacularRecipeResponse = {
  spoonacularId: number;
  title: string;
  imageUrl: string | null;
  readyInMinutes: number;
  servings: number;
  sourceUrl: string | null;
  sourceName: string | null;
  cuisines: string[];
  dishTypes: string[];
  diets: string[];
  healthScore: number;
  extendedIngredients: Array<{
    name: string;
    amount: number;
    unit: string;
    original: string;
    aisle?: string | null;
  }>;
  usedIngredients: Array<{
    name: string;
    amount: number;
    unit: string;
    original: string;
  }>;
  missedIngredients: Array<{
    name: string;
    amount: number;
    unit: string;
    original: string;
  }>;
  steps: string[];
};

type PantryMatchParams = {
  ingredients: string;
  maxReadyTime?: number;
  diet?: string;
  intolerances?: string;
  number?: number;
  maxMissingIngredients?: number;
  mealType?: string;
};

type FallbackParams = {
  ingredients: string;
  maxReadyTime?: number;
  diet?: string;
  intolerances?: string;
  number?: number;
  mealType?: string;
};

export async function fetchPantryMatchRecipes(
  params: PantryMatchParams
): Promise<SpoonacularRecipeResponse[]> {
  const searchParams = new URLSearchParams();
  searchParams.set("ingredients", params.ingredients);
  searchParams.set("number", String(params.number ?? 20));
  searchParams.set("ranking", "1");
  searchParams.set("ignorePantry", "false");
  searchParams.set("apiKey", SPOONACULAR_API_KEY);

  const searchResp = await fetch(`${SPOONACULAR_BASE}/recipes/findByIngredients?${searchParams.toString()}`);
  if (!searchResp.ok) {
    throw new Error(`findByIngredients failed ${searchResp.status}: ${await searchResp.text()}`);
  }

  const matches = await searchResp.json();
  // With ranking=1, recipes are sorted by max used ingredients.
  // Take recipes that use at least 2 pantry items — client-side pipeline
  // handles the real scoring by checking extendedIngredients against full pantry.
  const filtered = (matches || []).filter((recipe: any) => {
    const usedCount = recipe.usedIngredientCount ?? (recipe.usedIngredients?.length ?? 0);
    return usedCount >= 2;
  });

  if (filtered.length === 0) return [];

  // Cap hydration to top 8 recipes to conserve API points (informationBulk costs 1pt/recipe)
  const topFiltered = filtered.slice(0, 8);
  const ids = topFiltered.map((recipe: any) => recipe.id).join(",");
  const infoParams = new URLSearchParams();
  infoParams.set("ids", ids);
  infoParams.set("includeNutrition", "false");
  infoParams.set("apiKey", SPOONACULAR_API_KEY);

  const infoResp = await fetch(`${SPOONACULAR_BASE}/recipes/informationBulk?${infoParams.toString()}`);
  if (!infoResp.ok) {
    throw new Error(`informationBulk failed ${infoResp.status}: ${await infoResp.text()}`);
  }

  const hydrated = await infoResp.json();
  const matchLookup = new Map<number, any>(topFiltered.map((recipe: any) => [recipe.id, recipe]));

  return (hydrated || [])
    .map((recipe: any) => normalizeHydratedRecipe(recipe, matchLookup.get(recipe.id)))
    .filter((recipe: SpoonacularRecipeResponse) => {
      if (params.maxReadyTime && recipe.readyInMinutes > params.maxReadyTime) return false;
      if (params.mealType && !isMealCandidate(recipe, params.mealType)) return false;
      return !isDessertLike(recipe);
    });
}

export async function fetchFallbackRecipes(
  params: FallbackParams
): Promise<SpoonacularRecipeResponse[]> {
  const searchParams = new URLSearchParams();
  if (params.ingredients) searchParams.set("includeIngredients", params.ingredients);
  if (params.maxReadyTime) searchParams.set("maxReadyTime", String(params.maxReadyTime));
  if (params.diet) searchParams.set("diet", params.diet);
  if (params.intolerances) searchParams.set("intolerances", params.intolerances);
  searchParams.set("type", params.mealType || "main course,side dish,salad,breakfast,soup");
  searchParams.set("number", String(params.number ?? 5));
  searchParams.set("addRecipeInformation", "true");
  searchParams.set("fillIngredients", "true");
  searchParams.set("instructionsRequired", "true");
  searchParams.set("sort", "max-used-ingredients");
  searchParams.set("apiKey", SPOONACULAR_API_KEY);

  const resp = await fetch(`${SPOONACULAR_BASE}/recipes/complexSearch?${searchParams.toString()}`);
  if (!resp.ok) {
    throw new Error(`complexSearch failed ${resp.status}: ${await resp.text()}`);
  }

  const data = await resp.json();
  return ((data.results || []) as any[])
    .map((recipe) => normalizeHydratedRecipe(recipe))
    .filter((recipe) => !isDessertLike(recipe));
}

export async function fetchRecipeDetailsByIds(
  ids: number[]
): Promise<SpoonacularRecipeResponse[]> {
  if (!ids.length) return [];

  const infoParams = new URLSearchParams();
  infoParams.set("ids", ids.join(","));
  infoParams.set("includeNutrition", "false");
  infoParams.set("apiKey", SPOONACULAR_API_KEY);

  const infoResp = await fetch(`${SPOONACULAR_BASE}/recipes/informationBulk?${infoParams.toString()}`);
  if (!infoResp.ok) {
    throw new Error(`informationBulk failed ${infoResp.status}: ${await infoResp.text()}`);
  }

  const hydrated = await infoResp.json();
  return (hydrated || [])
    .map((recipe: any) => normalizeHydratedRecipe(recipe))
    .filter((recipe: SpoonacularRecipeResponse) => !isDessertLike(recipe));
}

export async function fetchIngredientSubstitutions(ingredientName: string): Promise<string[]> {
  const params = new URLSearchParams();
  params.set("ingredientName", ingredientName);
  params.set("apiKey", SPOONACULAR_API_KEY);

  const resp = await fetch(`${SPOONACULAR_BASE}/food/ingredients/substitutes?${params.toString()}`);
  if (!resp.ok) {
    throw new Error(`ingredient substitutes failed ${resp.status}: ${await resp.text()}`);
  }

  const data = await resp.json();
  return data.substitutes || [];
}

export async function convertIngredientAmount(
  ingredientName: string,
  sourceAmount: number,
  sourceUnit: string,
  targetUnit: string
): Promise<{ convertedAmount: number | null; targetUnit: string }> {
  const params = new URLSearchParams();
  params.set("ingredientName", ingredientName);
  params.set("sourceAmount", String(sourceAmount));
  params.set("sourceUnit", sourceUnit);
  params.set("targetUnit", targetUnit);
  params.set("apiKey", SPOONACULAR_API_KEY);

  const resp = await fetch(`${SPOONACULAR_BASE}/recipes/convert?${params.toString()}`);
  if (!resp.ok) {
    throw new Error(`convert failed ${resp.status}: ${await resp.text()}`);
  }

  const data = await resp.json();
  return {
    convertedAmount: data.targetAmount ?? null,
    targetUnit,
  };
}

function normalizeHydratedRecipe(recipe: any, pantryMatch?: any): SpoonacularRecipeResponse {
  return {
    spoonacularId: recipe.id,
    title: recipe.title,
    imageUrl: recipe.image ? recipe.image.replace("-312x231.", "-556x370.") : null,
    readyInMinutes: recipe.readyInMinutes || 30,
    servings: recipe.servings || 2,
    sourceUrl: recipe.sourceUrl || null,
    sourceName: recipe.sourceName || recipe.creditsText || null,
    cuisines: recipe.cuisines || [],
    dishTypes: recipe.dishTypes || [],
    diets: recipe.diets || [],
    healthScore: recipe.healthScore || 0,
    extendedIngredients: (recipe.extendedIngredients || []).map((ingredient: any) => ({
      name: ingredient.nameClean || ingredient.name,
      amount: ingredient.amount || 0,
      unit: ingredient.unit || "",
      original: ingredient.original || ingredient.originalName || ingredient.name,
      aisle: ingredient.aisle || null,
    })),
    usedIngredients: (pantryMatch?.usedIngredients || []).map((ingredient: any) => ({
      name: ingredient.name,
      amount: ingredient.amount || 0,
      unit: ingredient.unit || "",
      original: ingredient.original || ingredient.name,
    })),
    missedIngredients: (pantryMatch?.missedIngredients || []).map((ingredient: any) => ({
      name: ingredient.name,
      amount: ingredient.amount || 0,
      unit: ingredient.unit || "",
      original: ingredient.original || ingredient.name,
    })),
    steps: parseSteps(recipe),
  };
}

function parseSteps(recipe: any): string[] {
  const instructions = recipe.analyzedInstructions || [];
  if (!instructions.length) return [];
  return (instructions[0].steps || []).map((step: any) => step.step);
}

function isDessertLike(recipe: SpoonacularRecipeResponse): boolean {
  const haystack = [...recipe.dishTypes, recipe.title].join(" ").toLowerCase();
  return [
    "dessert", "ice cream", "sweet", "snack", "cookie", "cake", "brownie",
    "frosting", "pudding", "pie", "tart", "mousse", "fudge", "pastry",
    "candy", "cupcake", "donut", "doughnut", "cobbler", "parfait",
    "sorbet", "gelato", "macaron", "meringue", "truffle", "praline",
  ].some((term) => haystack.includes(term));
}

function isMealCandidate(recipe: SpoonacularRecipeResponse, mealType: string): boolean {
  const lower = mealType.toLowerCase();
  const haystack = [...recipe.dishTypes, recipe.title].join(" ").toLowerCase();

  if (lower.includes("breakfast")) return haystack.includes("breakfast") || haystack.includes("brunch");
  if (lower.includes("lunch")) return haystack.includes("lunch") || haystack.includes("salad") || haystack.includes("sandwich") || haystack.includes("soup");
  if (lower.includes("main")) return haystack.includes("main course") || haystack.includes("dinner") || haystack.includes("side dish");
  return true;
}
