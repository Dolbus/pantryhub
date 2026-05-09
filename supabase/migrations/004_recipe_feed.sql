-- PantryHub Migration 004: Recipe Feed
-- Adds columns for the AI-powered recipe discovery feed.
-- The existing recipes table is reused; these columns enable daily generation,
-- meal-type categorization, image URLs, and custom recipe tracking.

alter table public.recipes add column if not exists image_url text;
alter table public.recipes add column if not exists meal_type text default 'dinner';
alter table public.recipes add column if not exists source text default 'ai_daily';
alter table public.recipes add column if not exists generated_date date default current_date;
alter table public.recipes add column if not exists description text;
alter table public.recipes add column if not exists difficulty text default 'EASY';

create index if not exists idx_recipes_user_date on public.recipes(user_id, generated_date);
create index if not exists idx_recipes_meal_type on public.recipes(meal_type);
