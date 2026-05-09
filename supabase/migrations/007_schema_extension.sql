-- PantryHub Migration 007: Schema Extension & Bug Fixes
-- Extends existing tables, creates new tables, adds indexes, enables pg_cron cleanup.
-- Bug fixes: adds missing recipes.mood column, creates missing feedback table,
-- (pantry_items -> products fix is in Swift code, not SQL)

-- ============================================================
-- PART 1: ALTER EXISTING TABLES (add columns only)
-- ============================================================

-- 1a. recipes
ALTER TABLE public.recipes ADD COLUMN IF NOT EXISTS mood text;
ALTER TABLE public.recipes ADD COLUMN IF NOT EXISTS source_chat_query text;
ALTER TABLE public.recipes ADD COLUMN IF NOT EXISTS expires_at timestamptz;

-- 1b. cooked_recipes
ALTER TABLE public.cooked_recipes ADD COLUMN IF NOT EXISTS rating smallint;
ALTER TABLE public.cooked_recipes ADD COLUMN IF NOT EXISTS used_expiring_items boolean DEFAULT false;
ALTER TABLE public.cooked_recipes ADD COLUMN IF NOT EXISTS deduction_confirmed boolean DEFAULT false;
ALTER TABLE public.cooked_recipes ADD COLUMN IF NOT EXISTS servings_cooked integer;
ALTER TABLE public.cooked_recipes ADD COLUMN IF NOT EXISTS actual_cook_time_minutes integer;
ALTER TABLE public.cooked_recipes ADD COLUMN IF NOT EXISTS post_cook_note text;
ALTER TABLE public.cooked_recipes ADD CONSTRAINT cooked_recipes_rating_range
  CHECK (rating >= 1 AND rating <= 5);

-- 1c. recipe_interactions
ALTER TABLE public.recipe_interactions ADD COLUMN IF NOT EXISTS session_id uuid;
ALTER TABLE public.recipe_interactions ADD COLUMN IF NOT EXISTS source_tab text;
ALTER TABLE public.recipe_interactions ADD COLUMN IF NOT EXISTS time_of_day_bucket text;
ALTER TABLE public.recipe_interactions ADD COLUMN IF NOT EXISTS day_of_week smallint;
ALTER TABLE public.recipe_interactions ADD COLUMN IF NOT EXISTS expiry_triggered boolean DEFAULT false;
ALTER TABLE public.recipe_interactions ADD COLUMN IF NOT EXISTS metadata jsonb;
ALTER TABLE public.recipe_interactions ADD CONSTRAINT ri_source_tab_check
  CHECK (source_tab IN ('recommended','breakfast','lunch','dinner','snacks','chef_chat','cooked_before'));
ALTER TABLE public.recipe_interactions ADD CONSTRAINT ri_time_bucket_check
  CHECK (time_of_day_bucket IN ('morning','afternoon','evening','late_night'));
ALTER TABLE public.recipe_interactions ADD CONSTRAINT ri_day_of_week_check
  CHECK (day_of_week >= 0 AND day_of_week <= 6);

-- ============================================================
-- PART 2: CREATE NEW TABLES
-- ============================================================

-- 2a. user_preference_items (child table; existing user_preferences untouched)
CREATE TABLE IF NOT EXISTS public.user_preference_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id text NOT NULL,
  preference_value text NOT NULL,
  constraint_type text CHECK (constraint_type IN (
    'allergen','dietary_identity','ingredient_hate','ingredient_love',
    'equipment_missing','cuisine_avoid','cuisine_love'
  )),
  severity text CHECK (severity IN ('s1_hard_block','s2_intolerant','s3_soft_avoid')),
  added_via text DEFAULT 'onboarding' CHECK (added_via IN (
    'onboarding','settings','chef_chat_inferred','post_cook_feedback','passive_detection'
  )),
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.user_preference_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can CRUD own preference items"
  ON public.user_preference_items FOR ALL
  TO authenticated
  USING (auth.jwt()->>'sub' = user_id)
  WITH CHECK (auth.jwt()->>'sub' = user_id);

-- 2b. user_saved_recipes
CREATE TABLE IF NOT EXISTS public.user_saved_recipes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id text NOT NULL,
  recipe_id uuid NOT NULL REFERENCES public.recipes(id) ON DELETE CASCADE,
  saved_at timestamptz DEFAULT now(),
  source_tab text,
  personal_notes text,
  is_deleted boolean DEFAULT false,
  deleted_at timestamptz,
  updated_at timestamptz DEFAULT now(),
  UNIQUE (user_id, recipe_id)
);

ALTER TABLE public.user_saved_recipes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can CRUD own saved recipes"
  ON public.user_saved_recipes FOR ALL
  TO authenticated
  USING (auth.jwt()->>'sub' = user_id)
  WITH CHECK (auth.jwt()->>'sub' = user_id);

-- 2c. pantry_deduction_log
-- pantry_item_id is nullable with ON DELETE SET NULL so the log survives product deletion;
-- product_name snapshot preserves the original name.
CREATE TABLE IF NOT EXISTS public.pantry_deduction_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cook_id uuid NOT NULL REFERENCES public.cooked_recipes(id) ON DELETE CASCADE,
  user_id text NOT NULL,
  pantry_item_id uuid REFERENCES public.products(id) ON DELETE SET NULL,
  product_name text NOT NULL,
  quantity_deducted numeric(8,2) NOT NULL,
  unit text NOT NULL,
  item_expiry_date date,
  deducted_at timestamptz DEFAULT now()
);

ALTER TABLE public.pantry_deduction_log ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can CRUD own deduction logs"
  ON public.pantry_deduction_log FOR ALL
  TO authenticated
  USING (auth.jwt()->>'sub' = user_id)
  WITH CHECK (auth.jwt()->>'sub' = user_id);

-- 2d. chat_sessions
CREATE TABLE IF NOT EXISTS public.chat_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id text NOT NULL,
  started_at timestamptz DEFAULT now(),
  ended_at timestamptz,
  query_tags jsonb,
  recipes_suggested uuid[],
  recipes_cooked_from_session uuid[]
);

ALTER TABLE public.chat_sessions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can CRUD own chat sessions"
  ON public.chat_sessions FOR ALL
  TO authenticated
  USING (auth.jwt()->>'sub' = user_id)
  WITH CHECK (auth.jwt()->>'sub' = user_id);

-- 2e. chat_messages (normalized; replaces JSONB blob approach)
CREATE TABLE IF NOT EXISTS public.chat_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid NOT NULL REFERENCES public.chat_sessions(id) ON DELETE CASCADE,
  user_id text NOT NULL,
  role text NOT NULL CHECK (role IN ('user','assistant')),
  content text NOT NULL,
  created_at timestamptz DEFAULT now()
);

ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can CRUD own chat messages"
  ON public.chat_messages FOR ALL
  TO authenticated
  USING (auth.jwt()->>'sub' = user_id)
  WITH CHECK (auth.jwt()->>'sub' = user_id);

-- 2f. feedback (bug fix: table was never created but Swift code writes to it)
CREATE TABLE IF NOT EXISTS public.feedback (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id text,
  message text NOT NULL,
  created_at timestamptz DEFAULT now()
);

ALTER TABLE public.feedback ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can insert own feedback"
  ON public.feedback FOR INSERT
  TO authenticated
  WITH CHECK (auth.jwt()->>'sub' = user_id);

CREATE POLICY "Users can view own feedback"
  ON public.feedback FOR SELECT
  TO authenticated
  USING (auth.jwt()->>'sub' = user_id);

-- ============================================================
-- PART 3: INDEXES
-- ============================================================

CREATE INDEX IF NOT EXISTS idx_user_saved_recipes_user ON public.user_saved_recipes(user_id);
CREATE INDEX IF NOT EXISTS idx_user_saved_recipes_recipe ON public.user_saved_recipes(recipe_id);
CREATE INDEX IF NOT EXISTS idx_pantry_deduction_log_cook ON public.pantry_deduction_log(cook_id);
CREATE INDEX IF NOT EXISTS idx_pantry_deduction_log_user ON public.pantry_deduction_log(user_id);
CREATE INDEX IF NOT EXISTS idx_chat_sessions_user ON public.chat_sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_chat_sessions_started ON public.chat_sessions(user_id, started_at);
CREATE INDEX IF NOT EXISTS idx_chat_messages_session ON public.chat_messages(session_id, created_at);
CREATE INDEX IF NOT EXISTS idx_recipe_interactions_session ON public.recipe_interactions(session_id);
CREATE INDEX IF NOT EXISTS idx_recipe_interactions_expiry ON public.recipe_interactions(expiry_triggered);
CREATE INDEX IF NOT EXISTS idx_recipes_expires_at ON public.recipes(expires_at);
CREATE INDEX IF NOT EXISTS idx_recipes_source ON public.recipes(source);
CREATE INDEX IF NOT EXISTS idx_user_preference_items_user ON public.user_preference_items(user_id);

-- ============================================================
-- PART 4: pg_cron — nightly expired recipe cleanup at 3 AM UTC
-- ============================================================

CREATE EXTENSION IF NOT EXISTS pg_cron;

SELECT cron.schedule(
  'cleanup-expired-recipes',
  '0 3 * * *',
  $$DELETE FROM public.recipes WHERE expires_at IS NOT NULL AND expires_at < now()$$
);
