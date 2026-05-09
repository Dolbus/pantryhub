# PantryHub

> iOS pantry-aware cooking assistant — scan your pantry with vision AI, browse mood-based recipe feeds grounded in what you actually have, and cook hands-free with a real-time voice agent powered by Vertex AI Live.

**Status:** Pre-launch · App Store submission imminent · v1.0
**Platform:** iPhone (iOS 17+) · portrait-only

---

## What it does

- **Pantry capture.** Camera or gallery → multi-image upload → Gemini 2.5 Flash vision pass → confidence-banded results (`Likely match` / `Possible match` / `Unsure`) → mandatory user review/edit before commit. The review step is the trust firewall against AI hallucination.
- **Mood-aware recipe feed.** Three moods (`Tired` / `Normal` / `Cooking`) map to cook-time intent (under 20 min / 20–45 min / 45+ min). Each mood surfaces 6 recipes — 2 each for breakfast / lunch / dinner. Match scores are computed locally against the live pantry, not taken from the model.
- **Typed "Ask Chef" chat.** Persistent conversation backed by Gemini 2.5 Flash, with full recipe context, pantry awareness, and dietary preferences injected into every turn.
- **Voice "Ask Chef" cooking mode.** WSS to a Cloud Run proxy bridging into the Vertex AI Live BidiGenerateContent stream. Real-time audio in / audio out + transcripts. Ephemeral by design — no audio retention, no transcript persistence (privacy posture documented in the privacy manifest).
- **Cooking flow with auto-deduction.** After cooking, ingredients are deducted from the pantry using a unit-conversion service (tbsp → fullness, slices → fullness, count-based items handled separately). User confirms the deduction sheet before any pantry mutation.
- **Account & privacy.** Sign in with Apple + Email via Clerk. Full in-app account deletion via a security-definer Postgres RPC that walks all 18 user-owned tables in dependency-safe order — App Store guideline 5.1.1(v) compliant.

---

## Architecture

```
                ┌────────────────────────────────────┐
                │            iOS App                 │
                │  SwiftUI · Swift 5 · iOS 17+       │
                │  (Pantry · Recipes · My Kitchen)   │
                └────────────────┬───────────────────┘
                                 │
        ┌────────────────────────┼────────────────────────────┐
        │                        │                            │
        │ Auth (JWT)             │ HTTPS  + JWKS-verified JWT │ WSS + token
        │                        │                            │
        ▼                        ▼                            ▼
   ┌─────────┐         ┌─────────────────────┐     ┌────────────────────┐
   │  Clerk  │         │      Supabase       │     │   Cloud Run Proxy  │
   │  (auth  │         │  Postgres + RLS     │     │  Node.js + ws +    │
   │  + Sign │         │  Edge Functions     │     │  jose (JWKS verify)│
   │  in w/  │         │  (Deno · TS)        │     │                    │
   │  Apple) │         └──────────┬──────────┘     └─────────┬──────────┘
   └─────────┘                    │                          │
                                  ▼                          ▼
                       ┌──────────────────┐       ┌─────────────────────┐
                       │  Gemini 2.5      │       │  Vertex AI Live     │
                       │  Flash           │       │  gemini-live-2.5-   │
                       │  (vision +       │       │  flash-native-audio │
                       │  text)           │       │  (audio bidi)       │
                       └──────────────────┘       └─────────────────────┘
                                  │
                                  ▼
                         ┌──────────────────┐
                         │  Pexels API      │
                         │  (recipe imagery)│
                         └──────────────────┘
```

**Why this shape:**
- A custom domain (`voice.pantryhub.app`) sits in front of the Cloud Run proxy, decoupling the iOS bundle from the voice provider so the backend can be swapped without an App Store rebuild.
- Edge Functions verify Clerk JWTs against the JWKS at every request — no service-role queries are reachable without a verified user identity.
- Pantry images are fetched from Pexels keyed off a Gemini-supplied `imageSearchQuery`, then cached per recipe row in Supabase to avoid repeat lookups.

---

## Tech stack

| Layer | Stack |
|---|---|
| iOS | SwiftUI, Swift 5, iOS 17+, Combine, BackgroundTasks, AVFoundation |
| Auth | Clerk (Sign in with Apple + Email + Magic Link), JWT propagated to all backend layers |
| Backend DB | Supabase Postgres with Row-Level Security; security-definer RPCs for cross-table operations |
| Backend compute | Supabase Edge Functions (Deno + TypeScript) — JWKS-verified at the boundary |
| Voice proxy | Node.js + `ws` + `@google/genai` SDK + `jose` (JWKS), containerized for Cloud Run |
| AI — text + vision | `gemini-2.5-flash` (default), `gemini-3.1-flash-lite-preview` (recipe generation override) |
| AI — voice | `gemini-live-2.5-flash-native-audio` via Vertex AI Live BidiGenerateContent |
| Imagery | Pexels API |
| Identity on Cloud Run | Application Default Credentials → service account with `roles/aiplatform.user` |

---

## Engineering highlights

- **Authentication boundary.** Every Supabase Edge Function and the voice proxy WSS upgrade verify the Clerk JWT via JWKS (`jose` for Node, shared `_shared/clerkAuth.ts` for Deno) — not by decoding the payload, which would be forgeable.
- **App Store-compliant account deletion.** A `security definer` Postgres RPC (`delete_user_data`) walks 18 user-owned tables in foreign-key-safe order, authorized by the JWT `sub` claim. Single round trip from the client.
- **Privacy manifest.** Declares `AudioData`, `OtherUserContent`, plus Required Reasons API entries (`FileTimestamp`, `SystemBootTime`, `DiskSpace`).
- **Pantry scan trust model.** AI detection results go through a mandatory `ScanResultsView` with confidence-banded labels and per-row edit affordance before any database write — the firewall against vision-model hallucination.
- **Match-percent honesty pass.** Recipe match percentages are computed locally against the live pantry (`RecipeScoringEngine.trueMatchPercent`) rather than taken from the model. No floor clamps; no inflated scores. Direct match = 1.0, substitution = 0.5, normalized to ingredient count.
- **Voice watchdog.** iOS client implements a 30-second receive-watchdog and explicit handling of WSS close-code 1008 (auth rejection) so a stalled voice session can't hang the cooking flow.
- **Custom-domain seam.** `voice.pantryhub.app` fronts Cloud Run via DNS + managed TLS — provider, region, or even the underlying AI vendor can be swapped without an iOS rebuild.

---

## Repo structure

```
PantryHub/                  iOS app source (SwiftUI)
  PantryHub/
    Services/               Stores, AI services, scoring, persistence
    Config/                 AppConfig + Secrets.example.plist (template)
    Views/                  (inline at top level — HomeView, RecipeView, etc.)
supabase/
  functions/                Deno + TS edge functions
    _shared/clerkAuth.ts    Shared JWKS verifier
    ai-generate/            Recipe generation
    ai-vision/              Pantry scan
    ...
  migrations/               SQL migrations (incl. 011_delete_user_data.sql)
server-voice/               Node.js Cloud Run voice proxy
  index.js                  WSS server, JWKS verify, Vertex AI Live bridge
  Dockerfile                Container image
Nunito/                     Bundled fonts (Apache 2.0 / SIL OFL)
logo/                       Brand assets
spoonacular-test-images/    Stock recipe imagery used for vision testing
pantryhub-design-system.html  Design tokens + typography reference
```

---

## Local development

> ⚠️ Secrets live in `Config/Secrets.plist` and are gitignored. Use the included template:

```bash
cp PantryHub/PantryHub/Config/Secrets.example.plist \
   PantryHub/PantryHub/Config/Secrets.plist
```

Required keys (template documents them):
- `CLERK_PUBLISHABLE_KEY`
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`
- `VOICE_PROXY_URL` (e.g. `wss://voice.pantryhub.app/api/live-cooking`)

**iOS app:** open `PantryHub/PantryHub.xcodeproj` in Xcode, select an iOS 17+ simulator, run.

**Voice proxy (local):**
```bash
cd server-voice
npm install
gcloud auth application-default login    # ADC — no service-account key needed
node index.js
```

**Supabase migrations + edge functions:** see migration files under `supabase/migrations/` and deploy with `supabase functions deploy`.

---

## What's intentionally not in v1

- iPad and landscape — iPhone-only, portrait-only by design
- Push notifications — not entitled
- Voice transcript persistence — voice is ephemeral by privacy posture
- In-app subscription / paywall
- Multi-language label support beyond English

These are tracked for future versions.

---

## License

Copyright © 2026 Vaishnavi Iyer. All rights reserved. Source shared for portfolio and evaluation purposes — see [LICENSE](LICENSE).
