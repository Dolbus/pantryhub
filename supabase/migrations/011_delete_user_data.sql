-- Migration 011: Complete account deletion across all user-owned tables.
-- Apple Guideline 5.1.1(v) requires in-app account deletion to remove ALL
-- user data, not just the auth identity. The RPC below deletes everything
-- a Clerk user owns across the schema.
--
-- Security model:
--   * SECURITY DEFINER so it can bypass RLS (we already authorize via the
--     auth.jwt()->>'sub' check at the top — a user can only delete THEIR data).
--   * GRANTed only to the `authenticated` role.
--
-- Apply via Supabase SQL Editor or `supabase db push`.
--
-- Verification (replace <UID> with a test user):
--   select count(*) from public.products            where user_id = '<UID>';
--   select count(*) from public.recipes             where user_id = '<UID>';
--   select count(*) from public.user_preferences    where user_id = '<UID>';
--   ... after RPC, every count must be 0.

create or replace function public.delete_user_data(p_user_id text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- Authorization: the JWT must belong to the user whose data is being deleted.
  if (auth.jwt()->>'sub') is null or (auth.jwt()->>'sub') <> p_user_id then
    raise exception 'unauthorized: caller cannot delete data for another user';
  end if;

  -- Delete in dependency-safe order. Most child tables already cascade from
  -- their parents (products->pantry_units, recipes->recipe_*), but we delete
  -- them explicitly to keep this function self-documenting and resilient
  -- to future FK changes.

  -- Recipe sub-tables (cascade from recipes, but explicit for clarity)
  delete from public.recipe_ingredients
    where recipe_id in (select id from public.recipes where user_id = p_user_id);
  delete from public.recipe_steps
    where recipe_id in (select id from public.recipes where user_id = p_user_id);
  delete from public.recipe_tags
    where recipe_id in (select id from public.recipes where user_id = p_user_id);
  delete from public.recipe_substitutions
    where recipe_id in (select id from public.recipes where user_id = p_user_id);
  delete from public.recipes where user_id = p_user_id;

  -- Pantry
  delete from public.pantry_units
    where product_id in (select id from public.products where user_id = p_user_id);
  delete from public.products where user_id = p_user_id;
  delete from public.pantry_deduction_log where user_id = p_user_id;

  -- Preferences
  delete from public.user_preference_items where user_id = p_user_id;
  delete from public.user_preferences      where user_id = p_user_id;

  -- Saved + cooked + interactions
  delete from public.user_saved_recipes  where user_id = p_user_id;
  delete from public.recipe_interactions where user_id = p_user_id;
  delete from public.cooked_recipes      where user_id = p_user_id;

  -- Chat
  delete from public.chat_messages where user_id = p_user_id;
  delete from public.chat_sessions where user_id = p_user_id;

  -- Feedback / audit
  delete from public.feedback                          where user_id = p_user_id;
  delete from public.recommendation_history            where user_id = p_user_id;
  delete from public.recommendation_generation_runs    where user_id = p_user_id;

  -- Rate-limit counters keyed to this user
  delete from public.api_rate_limits where user_id = p_user_id;

  -- Profile last (anything referencing it should already be gone)
  delete from public.profiles where id = p_user_id;
end;
$$;

revoke all on function public.delete_user_data(text) from public;
grant execute on function public.delete_user_data(text) to authenticated;
