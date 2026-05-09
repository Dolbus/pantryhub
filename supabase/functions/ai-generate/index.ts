import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { verifiedUserIdFromAuthHeader } from "../_shared/clerkAuth.ts";

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY")!;
const OPENAI_API_KEY = Deno.env.get("OPENAI_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const GEMINI_BASE = "https://generativelanguage.googleapis.com/v1beta/models";
const OPENAI_BASE = "https://api.openai.com/v1/responses";

const RATE_LIMIT_PER_HOUR = 60;

interface RateLimitRow {
  user_id: string;
  endpoint: string;
  window_start: string;
  request_count: number;
}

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

  const allowed = await checkRateLimit(supabase, userId, "ai-generate");
  if (!allowed) {
    return new Response(
      JSON.stringify({ error: "Rate limit exceeded. Try again later." }),
      { status: 429 }
    );
  }

  const body = await req.json();
  const {
    provider = "gemini",
    action = "generateContent",
    prompt,
    model,
    requestJSON = false,
    messages,
    systemInstruction,
    useGrounding = false,
  } = body;

  try {
    if (provider === "gemini") {
      const geminiModel = model ?? "gemini-2.5-flash";
      const url = `${GEMINI_BASE}/${geminiModel}:generateContent`;

      let geminiBody: Record<string, unknown> = {};

      if (action === "generateChat" && messages) {
        const contents = messages.map((m: { role: string; text: string }) => ({
          role: m.role,
          parts: [{ text: m.text }],
        }));
        geminiBody = { contents };
        if (systemInstruction) {
          geminiBody.system_instruction = {
            parts: [{ text: systemInstruction }],
          };
        }
      } else {
        geminiBody = {
          contents: [{ parts: [{ text: prompt }] }],
        };
      }

      if (requestJSON) {
        geminiBody.generationConfig = {
          responseMimeType: "application/json",
        };
      }

      if (useGrounding) {
        geminiBody.tools = [{ google_search: {} }];
      }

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
    } else if (provider === "openai") {
      const openaiModel = model ?? "gpt-5.2";
      const openaiResp = await fetch(OPENAI_BASE, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${OPENAI_API_KEY}`,
        },
        body: JSON.stringify({
          model: openaiModel,
          input: prompt,
        }),
      });

      const data = await openaiResp.json();
      return new Response(JSON.stringify(data), {
        status: openaiResp.status,
        headers: { "Content-Type": "application/json" },
      });
    }

    return new Response(
      JSON.stringify({ error: `Unknown provider: ${provider}` }),
      { status: 400 }
    );
  } catch (error) {
    return new Response(
      JSON.stringify({ error: (error as Error).message }),
      { status: 500 }
    );
  }
});
