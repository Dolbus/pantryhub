-- Tracks which recipes were shown in "Recommended For You" to prevent repeats within 30 days.
-- One row per mood bucket per day per user.

CREATE TABLE recommendation_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id text NOT NULL,
    recipe_name text NOT NULL,
    recipe_id uuid REFERENCES recipes(id) ON DELETE SET NULL,
    mood text NOT NULL CHECK (mood IN ('tired', 'normal', 'cooking')),
    recommended_date date NOT NULL DEFAULT current_date,
    expiry_triggered boolean DEFAULT false,
    created_at timestamptz DEFAULT now()
);

-- Fast lookup: "give me this user's last 30 days of recommendations"
CREATE INDEX idx_rec_history_user_date
    ON recommendation_history(user_id, recommended_date DESC);

-- Enforce exactly 1 recommendation per mood per day per user
CREATE UNIQUE INDEX idx_rec_history_unique_day
    ON recommendation_history(user_id, mood, recommended_date);

-- RLS
ALTER TABLE recommendation_history ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users manage own recommendation history"
    ON recommendation_history FOR ALL
    USING (auth.jwt()->>'sub' = user_id);
