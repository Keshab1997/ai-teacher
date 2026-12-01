-- 0025: admin_recent_ai_requests() — what Deepa actually answered lately.
--
-- `teacher_ai_requests` is the gate's ledger: one row per AI call, with the
-- server's answer stored as JSONB (`response`) once `finish()` settles it. The
-- owner can see usage totals (`admin_usage_daily`, `admin_usage_top_users`) but
-- not a single answer, so a complaint like "Deepa said the wrong exam date"
-- could not be checked from the console at all.
--
-- This RPC returns the newest settled requests with the few fields the Server
-- tab renders: who, when, which action, how it ended, and — when the answer was
-- grounded in real-time context (0022) — whether it was grounded, how many
-- sources it cited, which provider answered and how long it took.
--
-- `status = 'reserved'` is excluded: those are in-flight or abandoned
-- reservations whose `response` is null, and they would only ever render as
-- blank rows. A `sources`/`latency_ms` that is not a plain integer in the JSON
-- becomes NULL rather than failing the whole listing.
--
-- Column names are the client's contract (`AdminAiRequest.fromJson` in
-- lib/services/admin_console_service.dart) — do not rename them.
--
-- House rules (same as 0002/0003/0020/0021): security definer, search_path
-- pinned, is_admin() guard first (SQLSTATE 42501), revoked from public/anon,
-- granted to authenticated only. Idempotent.
--
-- Check: PGLITE_MODULE=… node tool/test_service_role_grants.mjs   (isolated
-- engine, never a live project).

create or replace function public.admin_recent_ai_requests(p_limit integer default 20)
returns table (
  user_id uuid,
  display_name text,
  created_at timestamptz,
  action text,
  status text,
  grounded boolean,
  sources integer,
  provider text,
  latency_ms integer
)
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
    select r.user_id,
           coalesce(p.display_name, ''),
           r.created_at,
           r.action,
           r.status,
           (r.response ->> 'grounded')::boolean,
           case
             when coalesce(r.response ->> 'sources', '') ~ '^[0-9]+$'
               then (r.response ->> 'sources')::int
           end,
           coalesce(r.response ->> 'provider', ''),
           case
             when coalesce(r.response ->> 'latency_ms', '') ~ '^[0-9]+$'
               then (r.response ->> 'latency_ms')::int
           end
      from public.teacher_ai_requests r
      left join public.profiles p on p.id = r.user_id
     where r.status <> 'reserved'
     order by r.created_at desc
     limit greatest(1, least(coalesce(p_limit, 20), 50));
end;
$$;

revoke all on function public.admin_recent_ai_requests(integer) from public, anon;
grant execute on function public.admin_recent_ai_requests(integer) to authenticated;

notify pgrst, 'reload schema';
