// Supabase Edge Function: POST /functions/v1/admin-config
// Writes the one app_config row. Re-checks is_admin() with the caller's JWT, so
// the Flutter admin console cannot write config unless the account is an admin.

import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const ALLOWED_KEYS = [
  "welcome_video_url",
  "notice_en",
  "notice_bn",
  "free_scans_per_day",
  "free_doubts_per_day",
  "maintenance_mode",
  // 0008 — the runtime control plane. Keep this list in step with
  // supabase/migrations/0008_runtime_control_plane.sql: a column that is not
  // here is silently dropped from every save.
  "ai_enabled",
  "ai_enabled_notice_en",
  "ai_enabled_notice_bn",
  "premium_enabled",
  "paywall_enabled",
  "home_title_en",
  "home_title_bn",
  "home_tagline_en",
  "home_tagline_bn",
  "auth_title_en",
  "auth_title_bn",
  "auth_subtitle_en",
  "auth_subtitle_bn",
  "guest_login_enabled",
] as const;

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

  const { data: isAdmin, error: rpcError } = await supabase
    .rpc("is_admin", { p_user: userData.user.id });
  if (rpcError || isAdmin !== true) return json({ error: "not_admin" }, 403);

  const body = await req.json().catch(() => ({}));
  const patch: Record<string, unknown> = {};
  for (const key of ALLOWED_KEYS) {
    if (body[key] !== undefined) patch[key] = body[key];
  }
  if (Object.keys(patch).length === 0) return json({ error: "empty_patch" }, 400);

  patch.updated_at = new Date().toISOString();
  patch.updated_by = userData.user.email ?? userData.user.id;

  const { error } = await supabase
    .from("app_config")
    .upsert({ id: 1, ...patch }, { onConflict: "id" });
  if (error) {
    console.error("admin_config_write_failed", error);
    return json({ error: "write_failed" }, 500);
  }

  return json({ ok: true }, 200);
});

function json(payload: unknown, status: number): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
