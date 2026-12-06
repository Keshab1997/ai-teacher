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
  // 0022 — Deepa real-time: live-news lookup switch + the owner's exam calendar
  "realtime_search_enabled",
  "hub_web_search_enabled",
  "board_calendar_bn",
  "board_calendar_en",
  "syllabus_override",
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

  // Snapshot the row first so the audit trail can say what actually changed.
  const { data: before } = await supabase
    .from("app_config")
    .select("*")
    .eq("id", 1)
    .maybeSingle();

  patch.updated_at = new Date().toISOString();
  patch.updated_by = userData.user.email ?? userData.user.id;

  const { error } = await supabase
    .from("app_config")
    .upsert({ id: 1, ...patch }, { onConflict: "id" });
  if (error) {
    console.error("admin_config_write_failed", error);
    return json({ error: "write_failed" }, 500);
  }

  // Which allowed fields this save actually moved. null and undefined are the
  // same thing here, and each side is stringified and clipped so one long
  // notice cannot swallow the row.
  const clip = (value: unknown): string =>
    JSON.stringify(value ?? null).slice(0, 120);
  const changed = ALLOWED_KEYS.filter((key) =>
    key in patch &&
    JSON.stringify(patch[key] ?? null) !== JSON.stringify(before?.[key] ?? null)
  );
  const diff: Record<string, [string, string]> = {};
  for (const key of changed) {
    diff[key] = [clip(before?.[key]), clip(patch[key])];
  }

  // Service-role client, so RLS on admin_audit_log cannot block the row. The
  // config write already succeeded: a logging failure is reported, never fatal.
  const { error: auditError } = await supabase
    .from("admin_audit_log")
    .insert({
      actor: userData.user.id,
      actor_email: userData.user.email ?? "",
      action: "config.update",
      detail: JSON.stringify({ changed: Object.keys(diff), diff }).slice(0, 2000),
    });
  if (auditError) console.error("admin_config_audit_failed", auditError);

  return json({ ok: true, changed: Object.keys(diff) }, 200);
});

function json(payload: unknown, status: number): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
