import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { verifiedUserIdFromAuthHeader } from "../_shared/clerkAuth.ts";

const PEXELS_API_KEY = Deno.env.get("PEXELS_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const RATE_LIMIT_PER_HOUR = 200;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST",
  "Access-Control-Allow-Headers": "authorization, content-type",
};

const emptyResult = {
  imageUrl: null,
  photographerName: null,
  photographerUrl: null,
};

async function checkRateLimit(
  supabase: ReturnType<typeof createClient>,
  userId: string,
  endpoint: string
): Promise<boolean> {
  const windowStart = new Date();
  windowStart.setMinutes(0, 0, 0);
  const windowStr = windowStart.toISOString();

  const { data } = await supabase
    .from("api_rate_limits")
    .select("request_count")
    .eq("user_id", userId)
    .eq("endpoint", endpoint)
    .eq("window_start", windowStr)
    .single();

  if (data && data.request_count >= RATE_LIMIT_PER_HOUR) {
    return false;
  }

  await supabase.from("api_rate_limits").upsert(
    {
      user_id: userId,
      endpoint,
      window_start: windowStr,
      request_count: (data?.request_count ?? 0) + 1,
    },
    { onConflict: "user_id,endpoint,window_start" }
  );

  return true;
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const userId = await verifiedUserIdFromAuthHeader(req.headers.get("authorization"));
  if (!userId) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: { "Content-Type": "application/json", ...corsHeaders },
    });
  }

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  const allowed = await checkRateLimit(supabase, userId, "pexels-image");
  if (!allowed) {
    return new Response(
      JSON.stringify({ error: "Rate limit exceeded. Try again later." }),
      {
        status: 429,
        headers: { "Content-Type": "application/json", ...corsHeaders },
      }
    );
  }

  try {
    const body = await req.json();
    const { query } = body;

    if (!query || typeof query !== "string") {
      return new Response(JSON.stringify(emptyResult), {
        status: 200,
        headers: { "Content-Type": "application/json", ...corsHeaders },
      });
    }

    const pexelsUrl = `https://api.pexels.com/v1/search?query=${encodeURIComponent(query)}&per_page=5&orientation=landscape`;

    const pexelsResp = await fetch(pexelsUrl, {
      headers: { Authorization: PEXELS_API_KEY },
    });

    if (!pexelsResp.ok) {
      return new Response(JSON.stringify(emptyResult), {
        status: 200,
        headers: { "Content-Type": "application/json", ...corsHeaders },
      });
    }

    const data = await pexelsResp.json();

    if (!data.photos || data.photos.length === 0) {
      return new Response(JSON.stringify(emptyResult), {
        status: 200,
        headers: { "Content-Type": "application/json", ...corsHeaders },
      });
    }

    const photo = data.photos[0];

    return new Response(
      JSON.stringify({
        imageUrl: photo.src.landscape,
        photographerName: photo.photographer,
        photographerUrl: photo.photographer_url,
      }),
      {
        status: 200,
        headers: { "Content-Type": "application/json", ...corsHeaders },
      }
    );
  } catch {
    return new Response(JSON.stringify(emptyResult), {
      status: 200,
      headers: { "Content-Type": "application/json", ...corsHeaders },
    });
  }
});
