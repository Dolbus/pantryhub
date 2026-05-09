// Shared Clerk JWT verifier for all PantryHub edge functions.
//
// IMPORTANT: previous helpers decoded the JWT payload via atob() WITHOUT
// verifying the signature. Combined with service-role Supabase queries this
// allowed any caller to forge a token and act as any user. This module
// performs cryptographic verification against Clerk's JWKS.
//
// Required environment:
//   CLERK_ISSUER  e.g. https://ruling-buck-68.clerk.accounts.dev
//                       (or your production Clerk Frontend API URL)

import { createRemoteJWKSet, jwtVerify } from "https://deno.land/x/jose@v5.9.6/index.ts";

const CLERK_ISSUER = Deno.env.get("CLERK_ISSUER");

if (!CLERK_ISSUER) {
  console.error("[clerkAuth] CLERK_ISSUER env var is not set — every request will fail");
}

const JWKS = CLERK_ISSUER
  ? createRemoteJWKSet(new URL(`${CLERK_ISSUER}/.well-known/jwks.json`))
  : null;

export async function verifiedUserIdFromAuthHeader(
  authHeader: string | null
): Promise<string | null> {
  if (!authHeader?.startsWith("Bearer ")) return null;
  if (!JWKS || !CLERK_ISSUER) return null;
  const token = authHeader.slice(7).trim();
  if (!token) return null;
  try {
    const { payload } = await jwtVerify(token, JWKS, { issuer: CLERK_ISSUER });
    return typeof payload.sub === "string" ? payload.sub : null;
  } catch (err) {
    console.warn("[clerkAuth] JWT verification failed:", (err as Error).message);
    return null;
  }
}
