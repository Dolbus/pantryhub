-- Rate limiting table for edge function API calls
CREATE TABLE IF NOT EXISTS public.api_rate_limits (
    user_id text NOT NULL,
    endpoint text NOT NULL,
    window_start timestamptz NOT NULL DEFAULT date_trunc('hour', now()),
    request_count integer NOT NULL DEFAULT 1,
    PRIMARY KEY (user_id, endpoint, window_start)
);

ALTER TABLE public.api_rate_limits ENABLE ROW LEVEL SECURITY;

-- No user-facing RLS needed — only service role (edge functions) accesses this table

-- Cleanup old rate limit rows daily at 4 AM UTC
SELECT cron.schedule(
    'cleanup-rate-limits',
    '0 4 * * *',
    $$DELETE FROM public.api_rate_limits WHERE window_start < now() - interval '24 hours'$$
);
