// Supabase Edge Function: POST /functions/v1/verify-purchase
// Verifies a Google Play subscription purchase token with the Play Developer
// API and writes the entitlement. Called by the app right after a successful
// Play Billing purchase (and on every cold start to re-sync).
//
// Secrets needed:
//   PLAY_SERVICE_ACCOUNT_JSON  (full service-account JSON, one line)
//   PLAY_PACKAGE_NAME          (com.keshabstudios.aiteacher)
//   SUPABASE_SERVICE_ROLE_KEY  (provided by Supabase automatically)

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "https://deno.land/x/jose@v5.9.6/index.ts";

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

interface ServiceAccount {
  client_email: string;
  private_key: string;
  token_uri: string;
}

async function playAccessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const key = await importPKCS8(account.private_key, "RS256");
  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/androidpublisher",
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(account.client_email)
    .setAudience(account.token_uri)
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);

  const response = await fetch(account.token_uri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error(`token_exchange_failed: ${response.status}`);
  const payload = await response.json();
  return payload.access_token as string;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const authHeader = req.headers.get("Authorization") ?? "";
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const { data: userData, error: userError } = await supabase.auth.getUser(
    authHeader.replace(/^bearer\s+/i, ""),
  );
  if (userError || !userData?.user) return json({ error: "invalid_token" }, 401);

  const body = await req.json().catch(() => ({}));
  const purchaseToken = String(body.purchase_token ?? "");
  const productId = String(body.product_id ?? "");
  if (!purchaseToken || !productId) {
    return json({ error: "missing_purchase_token" }, 400);
  }

  const accountJson = Deno.env.get("PLAY_SERVICE_ACCOUNT_JSON");
  const packageName = Deno.env.get("PLAY_PACKAGE_NAME");
  if (!accountJson || !packageName) {
    return json({ error: "server_not_configured" }, 500);
  }

  try {
    const account = JSON.parse(accountJson) as ServiceAccount;
    const accessToken = await playAccessToken(account);
    const url =
      `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/` +
      `${packageName}/purchases/subscriptionsv2/tokens/${purchaseToken}`;
    const playResponse = await fetch(url, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    if (!playResponse.ok) {
      return json({ error: "play_verify_failed" }, 402);
    }
    const purchase = await playResponse.json();
    const state = String(purchase.subscriptionState ?? "");
    const active = state === "SUBSCRIPTION_STATE_ACTIVE" ||
      state === "SUBSCRIPTION_STATE_IN_GRACE_PERIOD";
    const expiresAt = purchase?.lineItems?.[0]?.expiryTime ?? null;

    await supabase.from("subscriptions").upsert({
      user_id: userData.user.id,
      plan_id: productId,
      platform: "play",
      purchase_token: purchaseToken,
      is_active: active,
      expires_at: expiresAt,
      updated_at: new Date().toISOString(),
    });

    return json({ active, expires_at: expiresAt }, 200);
  } catch (error) {
    console.error("verify_purchase_failed", error);
    return json({ error: "verify_failed" }, 500);
  }
});

function json(payload: unknown, status: number): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
