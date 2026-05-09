-- PantryHub Migration 003: Clerk Auth
-- Switches from Supabase Auth to Clerk. user_id becomes text (Clerk IDs like user_xxx).
-- Run in Supabase SQL Editor: https://supabase.com/dashboard/project/uipgydhflvxpxfuqzdxm/sql/new
--
-- IMPORTANT: This truncates products, recipes, and related tables. Start fresh.

-- 1. Drop RLS policies (they use auth.uid(); we'll recreate with auth.jwt()->>'sub')
drop policy if exists "Users can view own profile" on public.profiles;
drop policy if exists "Users can update own profile" on public.profiles;
drop policy if exists "Users can CRUD own products" on public.products;
drop policy if exists "Users can CRUD pantry_units for own products" on public.pantry_units;
drop policy if exists "Users can CRUD own recipes" on public.recipes;
drop policy if exists "Users can CRUD recipe_ingredients for own recipes" on public.recipe_ingredients;
drop policy if exists "Users can CRUD recipe_steps for own recipes" on public.recipe_steps;
drop policy if exists "Users can CRUD recipe_tags for own recipes" on public.recipe_tags;
drop policy if exists "Users can CRUD recipe_substitutions for own recipes" on public.recipe_substitutions;

-- 2. Drop Supabase Auth trigger and function
drop trigger if exists on_auth_user_created on auth.users;
drop function if exists public.handle_new_user();

-- 3. Truncate tables (start fresh)
truncate table public.profiles, public.products, public.recipes cascade;

-- 4. Alter products: user_id uuid -> text
alter table public.products drop constraint if exists products_user_id_fkey;
alter table public.products alter column user_id type text using user_id::text;

-- 5. Alter recipes: user_id uuid -> text
alter table public.recipes drop constraint if exists recipes_user_id_fkey;
alter table public.recipes alter column user_id type text using user_id::text;

-- 6. Drop and recreate profiles (id was uuid referencing auth.users)
drop table if exists public.profiles;
create table public.profiles (
  id text primary key,
  display_name text,
  avatar_url text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- 7. Recreate RLS policies using Clerk user ID (auth.jwt()->>'sub')
create policy "Users can view own profile"
  on public.profiles for select
  to authenticated
  using ((auth.jwt()->>'sub') = id);

create policy "Users can update own profile"
  on public.profiles for update
  to authenticated
  using ((auth.jwt()->>'sub') = id);

create policy "Users can insert own profile"
  on public.profiles for insert
  to authenticated
  with check ((auth.jwt()->>'sub') = id);

create policy "Users can CRUD own products"
  on public.products for all
  to authenticated
  using ((auth.jwt()->>'sub') = user_id)
  with check ((auth.jwt()->>'sub') = user_id);

create policy "Users can CRUD pantry_units for own products"
  on public.pantry_units for all
  to authenticated
  using (exists (select 1 from public.products p where p.id = product_id and (auth.jwt()->>'sub') = p.user_id))
  with check (exists (select 1 from public.products p where p.id = product_id and (auth.jwt()->>'sub') = p.user_id));

create policy "Users can CRUD own recipes"
  on public.recipes for all
  to authenticated
  using ((auth.jwt()->>'sub') = user_id)
  with check ((auth.jwt()->>'sub') = user_id);

create policy "Users can CRUD recipe_ingredients for own recipes"
  on public.recipe_ingredients for all
  to authenticated
  using (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id))
  with check (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id));

create policy "Users can CRUD recipe_steps for own recipes"
  on public.recipe_steps for all
  to authenticated
  using (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id))
  with check (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id));

create policy "Users can CRUD recipe_tags for own recipes"
  on public.recipe_tags for all
  to authenticated
  using (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id))
  with check (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id));

create policy "Users can CRUD recipe_substitutions for own recipes"
  on public.recipe_substitutions for all
  to authenticated
  using (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id))
  with check (exists (select 1 from public.recipes r where r.id = recipe_id and (auth.jwt()->>'sub') = r.user_id));
