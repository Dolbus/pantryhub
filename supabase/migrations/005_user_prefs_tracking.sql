-- PantryHub Migration 005: User Preferences & Recipe Interaction Tracking
-- Adds user dietary preferences/allergens, recipe interaction logging,
-- and cooked recipe history for the redesigned Recipe tab.

-- 1. User Preferences (allergens + dietary)
create table if not exists public.user_preferences (
  user_id text primary key,
  allergens text[] default '{}',
  dietary_preferences text[] default '{}',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

alter table public.user_preferences enable row level security;

create policy "Users can view own preferences"
  on public.user_preferences for select
  using (auth.jwt()->>'sub' = user_id);

create policy "Users can insert own preferences"
  on public.user_preferences for insert
  with check (auth.jwt()->>'sub' = user_id);

create policy "Users can update own preferences"
  on public.user_preferences for update
  using (auth.jwt()->>'sub' = user_id);

-- 2. Recipe Interactions (tap, save, cook events)
create table if not exists public.recipe_interactions (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  recipe_id uuid not null,
  recipe_name text not null default '',
  interaction_type text not null check (interaction_type in ('tap', 'save', 'cook')),
  created_at timestamptz default now()
);

create index if not exists idx_recipe_interactions_user
  on public.recipe_interactions(user_id, created_at desc);

create index if not exists idx_recipe_interactions_type
  on public.recipe_interactions(user_id, interaction_type);

alter table public.recipe_interactions enable row level security;

create policy "Users can view own interactions"
  on public.recipe_interactions for select
  using (auth.jwt()->>'sub' = user_id);

create policy "Users can insert own interactions"
  on public.recipe_interactions for insert
  with check (auth.jwt()->>'sub' = user_id);

-- 3. Cooked Recipes (history for "Recently Cooked" section)
create table if not exists public.cooked_recipes (
  id uuid primary key default gen_random_uuid(),
  user_id text not null,
  recipe_id uuid not null,
  recipe_name text not null default '',
  cooked_at timestamptz default now(),
  emoji_cover text default '🍳',
  image_url text,
  cook_time text default '30 min'
);

create index if not exists idx_cooked_recipes_user
  on public.cooked_recipes(user_id, cooked_at desc);

alter table public.cooked_recipes enable row level security;

create policy "Users can view own cooked recipes"
  on public.cooked_recipes for select
  using (auth.jwt()->>'sub' = user_id);

create policy "Users can insert own cooked recipes"
  on public.cooked_recipes for insert
  with check (auth.jwt()->>'sub' = user_id);

create policy "Users can delete own cooked recipes"
  on public.cooked_recipes for delete
  using (auth.jwt()->>'sub' = user_id);
