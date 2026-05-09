-- Recommendation pipeline state for pantry-first exact/substitution/fallback flows.
-- Adds persisted metadata to recipes plus an audit table for generation runs.

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS timezone text DEFAULT 'UTC';

ALTER TABLE public.recipes
  ADD COLUMN IF NOT EXISTS generation_type text,
  ADD COLUMN IF NOT EXISTS confidence_tier text DEFAULT 'exact',
  ADD COLUMN IF NOT EXISTS missing_ingredient_count integer DEFAULT 0,
  ADD COLUMN IF NOT EXISTS missing_ingredients_summary text,
  ADD COLUMN IF NOT EXISTS approved_substitutions_summary text,
  ADD COLUMN IF NOT EXISTS generation_source text,
  ADD COLUMN IF NOT EXISTS generation_version integer DEFAULT 1,
  ADD COLUMN IF NOT EXISTS section_rank integer;

CREATE INDEX IF NOT EXISTS idx_recipes_generation_lookup
  ON public.recipes(user_id, generated_date, mood, generation_type, section_rank);

CREATE TABLE IF NOT EXISTS public.recommendation_generation_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id text NOT NULL,
  generated_date date NOT NULL,
  mood text NOT NULL,
  generation_type text NOT NULL,
  source text NOT NULL,
  status text NOT NULL,
  exact_candidate_count integer NOT NULL DEFAULT 0,
  substitution_candidate_count integer NOT NULL DEFAULT 0,
  fallback_candidate_count integer NOT NULL DEFAULT 0,
  failure_reason text,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_recommendation_generation_runs_user_date
  ON public.recommendation_generation_runs(user_id, generated_date DESC, mood, generation_type);

ALTER TABLE public.recommendation_generation_runs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can CRUD own recommendation generation runs" ON public.recommendation_generation_runs;
CREATE POLICY "Users can CRUD own recommendation generation runs"
  ON public.recommendation_generation_runs FOR ALL
  USING ((auth.jwt()->>'sub') = user_id)
  WITH CHECK ((auth.jwt()->>'sub') = user_id);
