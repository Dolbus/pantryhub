-- PantryHub Supabase Migration
-- Run this in your Supabase project: SQL Editor → New query → paste and run
-- Migration order: profiles → products → pantry_units → recipes → recipe_ingredients → recipe_steps → recipe_tags → recipe_substitutions

-- 1. Profiles (extends auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  display_name text,
  avatar_url text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- Trigger: create profile on signup
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, new.raw_user_meta_data->>'full_name');
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 2. Products (PantryItem) - no folder_id in Phase 1
create table if not exists public.products (
  id uuid primary key,
  user_id uuid not null references auth.users on delete cascade,
  name text not null,
  brand text default '',
  category text not null check (category in ('Meat','Seafood','Dairy','Bakery','Leftovers','Produce','Beverages','Snacks')),
  location text not null check (location in ('Unassigned','Fridge','Freezer','Pantry','Shelves')),
  expiry_date timestamptz,
  emoji_representation text default '📦',
  silhouette_symbol text default 'cube.fill',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- 3. Pantry units
create table if not exists public.pantry_units (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products on delete cascade,
  fullness float not null check (fullness >= 0 and fullness <= 1),
  is_opened boolean not null,
  sort_order int default 0
);

-- 4. Recipes
create table if not exists public.recipes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  name text not null,
  cook_time text,
  servings int default 2,
  emoji_cover text default '🍽️',
  match_percent int,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- 5. Recipe ingredients (with DeductionItem fields)
create table if not exists public.recipe_ingredients (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references public.recipes on delete cascade,
  name text not null,
  quantity text,
  unit text,
  amount float,
  is_fractional_unit boolean default false,
  fullness_delta float,
  pantry_item_id uuid references public.products on delete set null,
  sort_order int default 0
);

-- 6. Recipe steps
create table if not exists public.recipe_steps (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references public.recipes on delete cascade,
  step_number int not null,
  content text not null
);

-- 7. Recipe tags
create table if not exists public.recipe_tags (
  recipe_id uuid not null references public.recipes on delete cascade,
  tag text not null,
  primary key (recipe_id, tag)
);

-- 8. Recipe substitutions
create table if not exists public.recipe_substitutions (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references public.recipes on delete cascade,
  substitution text not null,
  sort_order int default 0
);

-- RLS: Enable and create policies
alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.pantry_units enable row level security;
alter table public.recipes enable row level security;
alter table public.recipe_ingredients enable row level security;
alter table public.recipe_steps enable row level security;
alter table public.recipe_tags enable row level security;
alter table public.recipe_substitutions enable row level security;

-- Profiles: users can read/update own
create policy "Users can view own profile" on public.profiles for select using (auth.uid() = id);
create policy "Users can update own profile" on public.profiles for update using (auth.uid() = id);

-- Products: full CRUD for own
create policy "Users can CRUD own products" on public.products for all using (auth.uid() = user_id);

-- Pantry units: via products (RLS on products cascades; we need explicit policy for joins)
create policy "Users can CRUD pantry_units for own products" on public.pantry_units
  for all using (exists (select 1 from public.products p where p.id = product_id and p.user_id = auth.uid()));

-- Recipes: full CRUD for own
create policy "Users can CRUD own recipes" on public.recipes for all using (auth.uid() = user_id);

-- Recipe ingredients, steps, tags, substitutions: via recipes
create policy "Users can CRUD recipe_ingredients for own recipes" on public.recipe_ingredients
  for all using (exists (select 1 from public.recipes r where r.id = recipe_id and r.user_id = auth.uid()));
create policy "Users can CRUD recipe_steps for own recipes" on public.recipe_steps
  for all using (exists (select 1 from public.recipes r where r.id = recipe_id and r.user_id = auth.uid()));
create policy "Users can CRUD recipe_tags for own recipes" on public.recipe_tags
  for all using (exists (select 1 from public.recipes r where r.id = recipe_id and r.user_id = auth.uid()));
create policy "Users can CRUD recipe_substitutions for own recipes" on public.recipe_substitutions
  for all using (exists (select 1 from public.recipes r where r.id = recipe_id and r.user_id = auth.uid()));
