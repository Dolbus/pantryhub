import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { verifiedUserIdFromAuthHeader } from "../_shared/clerkAuth.ts";

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const GEMINI_BASE = "https://generativelanguage.googleapis.com/v1beta/models";
const RATE_LIMIT_PER_HOUR = 30;

async function checkRateLimit(
  supabase: ReturnType<typeof createClient>,
  userId: string
): Promise<boolean> {
  const windowStart = new Date();
  windowStart.setMinutes(0, 0, 0);
  const windowStr = windowStart.toISOString();

  const { data } = await supabase
    .from("api_rate_limits")
    .select("request_count")
    .eq("user_id", userId)
    .eq("endpoint", "ai-vision")
    .eq("window_start", windowStr)
    .single();

  if (data && data.request_count >= RATE_LIMIT_PER_HOUR) {
    return false;
  }

  await supabase.from("api_rate_limits").upsert(
    {
      user_id: userId,
      endpoint: "ai-vision",
      window_start: windowStr,
      request_count: (data?.request_count ?? 0) + 1,
    },
    { onConflict: "user_id,endpoint,window_start" }
  );

  return true;
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "POST",
        "Access-Control-Allow-Headers": "authorization, content-type",
      },
    });
  }

  const userId = await verifiedUserIdFromAuthHeader(req.headers.get("authorization"));
  if (!userId) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
    });
  }

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  const allowed = await checkRateLimit(supabase, userId);
  if (!allowed) {
    return new Response(
      JSON.stringify({ error: "Rate limit exceeded. Try again later." }),
      { status: 429 }
    );
  }

  try {
    const body = await req.json();
    const {
      prompt,
      images,
      model = "gemini-2.5-flash",
      requestJSON = false,
    } = body;

    // Build multimodal parts: images first, then text
    const parts: Record<string, unknown>[] = [];
    if (images && Array.isArray(images)) {
      for (const img of images) {
        parts.push({
          inline_data: {
            mime_type: img.mimeType ?? "image/jpeg",
            data: img.data, // base64 string
          },
        });
      }
    }
    parts.push({ text: prompt });

    const geminiBody: Record<string, unknown> = {
      contents: [{ parts }],
    };

    if (requestJSON) {
      geminiBody.generationConfig = {
        responseMimeType: "application/json",
      };
    }

    const url = `${GEMINI_BASE}/${model}:generateContent`;
    const geminiResp = await fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": GEMINI_API_KEY,
      },
      body: JSON.stringify(geminiBody),
    });

    const data = await geminiResp.json();
    return new Response(JSON.stringify(data), {
      status: geminiResp.status,
      headers: { "Content-Type": "application/json" },
    });
  } catch (error) {
    return new Response(
      JSON.stringify({ error: (error as Error).message }),
      { status: 500 }
    );
  }
});
