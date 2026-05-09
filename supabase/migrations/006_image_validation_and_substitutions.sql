-- PantryHub Migration 006: Image Validation & Per-Ingredient Substitutions
-- Adds image_validated flag to recipes for filtering broken image URLs.
-- Adds per-ingredient substitution column for true match % calculation.

-- 1. Image validation flag on recipes
alter table public.recipes add column if not exists image_validated boolean default false;

-- 2. Per-ingredient substitution (e.g. "Margarine" as a substitute for "Butter")
alter table public.recipe_ingredients add column if not exists substitution text;
