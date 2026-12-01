-- AI Teacher — admin console v2: users v2, activity feed, promos, audit, ping
--
-- Everything the console's Students / Overview / Promos / Server tabs need that
-- 0003 did not ship yet. House rules are unchanged:
--
--   * every RPC is `security definer` and pins `set search_path = public`;
--   * every RPC opens with the `is_admin()` guard (SQLSTATE 42501, message
--     `not_admin`) — the Flutter console is a convenience, never the gate;
--   * every RPC is `revoke all … from public, anon` and granted to
--     `authenticated` only. The guard, not the grant, decides who reads data.
--
-- Column names are the client's contract (`lib/services/admin_console_service.dart`
-- → `AdminUserRow`, `AdminActivityRow`, `AdminPromoCodeRow`, `AdminAuditRow`).
-- Renaming one here silently zeroes a field in the app: change both together.

create extension if not exists pgcrypto;

-- 0. Audit trail -------------------------------------------------------------
-- Who did what to whom. RLS on, zero policies, no client grants: the only write
-- path is the definer functions below, the only read path is admin_audit_list().
create table if not exists public.admin_audit_log (
  id bigserial primary key,
  actor uuid,
  actor_email text not null default '',
  action text not null,
  target_user_id uuid,
  target_name text not null default '',
  detail text not null default '',
  created_at timestamptz not null default now()
);

alter table public.admin_audit_log enable row level security;
revoke all on public.admin_audit_log from public, anon, authenticated;
create index if not exists admin_audit_log_created_at_idx
  on public.admin_audit_log (created_at desc, id desc);

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant all on public.admin_audit_log to service_role';
    execute 'grant usage, select on sequence public.admin_audit_log_id_seq to service_role';
  end if;
end $$;

-- 0b. sha256 hex helper ------------------------------------------------------
-- `digest()` lives in pgcrypto, which Supabase normally installs in the
-- `extensions` schema while `create extension` above may place it in `public`.
-- One tiny helper with both schemas on its search_path keeps the RPCs
-- themselves pinned to `public` and works on either layout. It reads no tables
-- and is granted to nobody: only the definer RPCs call it.
create or replace function public.sha256_hex(p_text text)
returns text
language sql
immutable
security definer
set search_path = public, extensions
as $$
  select encode(digest(coalesce(p_text, ''), 'sha256'), 'hex');
$$;

revoke all on function public.sha256_hex(text) from public, anon, authenticated;

-- 1. Users page v2 ------------------------------------------------------------
-- Adds email (auth.users), role, board, an optional p_sort and id-prefix search.
-- The return type changed, so the old 3-argument function is dropped first.
-- p_sort keeps its default, so the console's three-argument call — and any
-- PostgREST request that omits `p_sort` when it wants the newest-first list —
-- still resolves to this one function.
drop function if exists public.admin_users_page(text, int, int);

create or replace function public.admin_users_page(
  p_query text default '',
  p_limit int default 100,
  p_offset int default 0,
  p_sort text default 'newest'
)
returns table (
  id uuid,
  display_name text,
  email text,
  role text,
  class_level text,
  board text,
  language text,
  created_at timestamptz,
  is_premium boolean,
  plan_id text,
  plan_platform text,
  expires_at timestamptz,
  pages_count bigint,
  scans_30d bigint,
  doubts_30d bigint,
  tokens_30d bigint,
  last_active timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
  -- `3F9C1E2A` / `1000-0000` is the id the console shows, so it must be the id
  -- it can search: dashes are stripped and the prefix is matched case-blind.
  -- Four characters minimum, because a class number like `8` or `10` is itself
  -- valid hex and would otherwise prefix-match every student in the school.
  v_hex text := replace(lower(coalesce(v_query, '')), '-', '');
  v_is_hex boolean := length(v_hex) >= 4
                      and v_hex ~* '^[0-9a-f]{4,32}$';
  v_sort text := lower(btrim(coalesce(p_sort, '')));
  v_today date := (now() at time zone 'utc')::date;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if v_sort not in ('newest', 'ai30d', 'name') then
    v_sort := 'newest';
  end if;
  return query
    select b.id,
           b.display_name,
           b.email,
           b.role,
           b.class_level,
           b.board,
           b.language,
           b.created_at,
           b.is_premium,
           b.plan_id,
           b.plan_platform,
           b.expires_at,
           b.pages_count,
           b.scans_30d,
           b.doubts_30d,
           b.tokens_30d,
           b.last_active
      from (
        select p.id,
               coalesce(p.display_name, '') as display_name,
               coalesce(au.email, '') as email,
               coalesce(p.role, 'student') as role,
               coalesce(p.class_level, '') as class_level,
               coalesce(p.board, '') as board,
               p.language,
               p.created_at,
               coalesce(public.is_premium(p.id), false) as is_premium,
               s.plan_id,
               s.platform as plan_platform,
               s.expires_at,
               (select count(*) from public.study_pages sp
                 where sp.user_id = p.id) as pages_count,
               (select count(*) from public.ai_usage u
                 where u.user_id = p.id and u.kind = 'scan'
                   and u.day > v_today - 30) as scans_30d,
               (select count(*) from public.ai_usage u
                 where u.user_id = p.id and u.kind = 'doubt'
                   and u.day > v_today - 30) as doubts_30d,
               coalesce((select sum(u.tokens_prompt + u.tokens_output)
                           from public.ai_usage u
                          where u.user_id = p.id and u.day > v_today - 30), 0)::bigint
                 as tokens_30d,
               (select max(u.created_at) from public.ai_usage u
                 where u.user_id = p.id) as last_active
          from public.profiles p
          left join public.subscriptions s on s.user_id = p.id
          left join auth.users au on au.id = p.id
         where v_query is null
            or coalesce(p.display_name, '') ilike '%' || v_query || '%'
            or coalesce(au.email, '') ilike '%' || v_query || '%'
            or coalesce(p.class_level, '') ilike '%' || v_query || '%'
            or (v_is_hex
                and replace(p.id::text, '-', '') ilike v_hex || '%')
      ) b
     order by
       case when v_sort = 'ai30d' then b.tokens_30d end desc nulls last,
       case when v_sort = 'name' then lower(b.display_name) end asc nulls last,
       b.created_at desc,
       b.id
     limit greatest(1, least(coalesce(p_limit, 100), 500))
    offset greatest(0, coalesce(p_offset, 0));
end;
$$;

revoke all on function public.admin_users_page(text, int, int, text) from public, anon;
grant execute on function public.admin_users_page(text, int, int, text) to authenticated;
-- 0004 handed every admin RPC to service_role for the Edge Functions; the drop
-- above took that grant with it, so it is restored here for the new signature.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.admin_users_page(text, int, int, text) '
            'to service_role';
  end if;
end $$;

-- 2. Heaviest AI users v2 -----------------------------------------------------
-- Same shape as 0003 plus email and class_level, so the Usage tab can label a
-- row the same way the Students tab does.
drop function if exists public.admin_usage_top_users(int, int);

create or replace function public.admin_usage_top_users(
  p_days int default 7,
  p_limit int default 10
)
returns table (
  user_id uuid,
  display_name text,
  email text,
  class_level text,
  is_premium boolean,
  scans bigint,
  doubts bigint,
  tokens bigint
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_days int := greatest(1, least(coalesce(p_days, 7), 180));
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
    select u.user_id,
           coalesce(p.display_name, ''),
           coalesce(au.email, ''),
           coalesce(p.class_level, ''),
           coalesce(public.is_premium(u.user_id), false),
           count(*) filter (where u.kind = 'scan'),
           count(*) filter (where u.kind = 'doubt'),
           coalesce(sum(u.tokens_prompt + u.tokens_output), 0)
      from public.ai_usage u
      left join public.profiles p on p.id = u.user_id
      left join auth.users au on au.id = u.user_id
     where u.day > (now() at time zone 'utc')::date - v_days
     group by u.user_id, p.display_name, p.class_level, au.email
     order by 8 desc
     limit greatest(1, least(coalesce(p_limit, 10), 100));
end;
$$;

revoke all on function public.admin_usage_top_users(int, int) from public, anon;
grant execute on function public.admin_usage_top_users(int, int) to authenticated;
-- Same 0004 parity as admin_users_page above.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.admin_usage_top_users(int, int) to service_role';
  end if;
end $$;

-- 3. Recent activity feed -----------------------------------------------------
-- Newest AI calls (scans / doubts) merged with sign-ups, newest first.
-- `subject` is reserved: ai_usage does not record a subject yet, so it is ''
-- until the teacher-ai function starts writing one. A scan row reports one
-- page (`pages_count = 1`); doubts and sign-ups report none.
create or replace function public.admin_recent_activity(p_limit int default 20)
returns table (
  user_id uuid,
  display_name text,
  email text,
  kind text,
  subject text,
  pages_count bigint,
  tokens bigint,
  is_premium boolean,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 200));
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
    with activity as (
      (select u.user_id,
              coalesce(p.display_name, '') as display_name,
              coalesce(au.email, '') as email,
              u.kind::text as kind,
              ''::text as subject,
              (case when u.kind = 'scan' then 1 else 0 end)::bigint as pages_count,
              (u.tokens_prompt + u.tokens_output)::bigint as tokens,
              coalesce(public.is_premium(u.user_id), false) as is_premium,
              u.created_at
         from public.ai_usage u
         left join public.profiles p on p.id = u.user_id
         left join auth.users au on au.id = u.user_id
        order by u.created_at desc
        limit v_limit)
      union all
      (select p.id,
              coalesce(p.display_name, '') as display_name,
              coalesce(au.email, '') as email,
              'signup'::text as kind,
              ''::text as subject,
              0::bigint as pages_count,
              0::bigint as tokens,
              coalesce(public.is_premium(p.id), false) as is_premium,
              p.created_at
         from public.profiles p
         left join auth.users au on au.id = p.id
        order by p.created_at desc
        limit v_limit)
    )
    select a.user_id, a.display_name, a.email, a.kind, a.subject,
           a.pages_count, a.tokens, a.is_premium, a.created_at
      from activity a
     order by a.created_at desc, a.kind
     limit v_limit;
end;
$$;

revoke all on function public.admin_recent_activity(int) from public, anon;
grant execute on function public.admin_recent_activity(int) to authenticated;

-- 4. Promo codes --------------------------------------------------------------
-- Admin-only, so the clear text `code` is listed here (students only ever hold
-- the hash they redeem). 0002 already grants RLS access to admins; this is the
-- console's read path with the redeemer's name attached.
create or replace function public.admin_promo_list(p_limit int default 50)
returns table (
  sha256 text,
  code text,
  note text,
  created_by uuid,
  created_at timestamptz,
  redeemed_by uuid,
  redeemed_by_name text,
  redeemed_at timestamptz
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
    select pc.sha256,
           pc.code,
           pc.note,
           pc.created_by,
           pc.created_at,
           pc.redeemed_by,
           coalesce(rp.display_name, '') as redeemed_by_name,
           pc.redeemed_at
      from public.promo_codes pc
      left join public.profiles rp on rp.id = pc.redeemed_by
     order by pc.created_at desc, pc.sha256
     limit greatest(1, least(coalesce(p_limit, 50), 500));
end;
$$;

revoke all on function public.admin_promo_list(int) from public, anon;
grant execute on function public.admin_promo_list(int) to authenticated;

-- Codes are generated by the console, arrive in clear text and are stored with
-- their sha256 (that hash is what `redeem_promo()` looks up, so a student never
-- needs anything but the code itself). Duplicates are ignored rather than
-- overwritten, so a re-run of the same batch cannot rotate an existing code.
create or replace function public.admin_promo_create(
  p_codes text[],
  p_note text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_email text := '';
  v_code text;
  v_added int := 0;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select coalesce(au.email, '') into v_email
    from auth.users au where au.id = v_actor;

  foreach v_code in array coalesce(p_codes, array[]::text[]) loop
    v_code := btrim(v_code);
    continue when coalesce(v_code, '') = '';
    insert into public.promo_codes (sha256, code, note, created_by)
    values (public.sha256_hex(v_code), v_code, coalesce(p_note, ''), v_actor)
    on conflict (sha256) do nothing;
    if found then
      v_added := v_added + 1;
    end if;
  end loop;

  if v_added > 0 then
    insert into public.admin_audit_log
      (actor, actor_email, action, target_user_id, target_name, detail)
    values (v_actor, coalesce(v_email, ''), 'promo.create', null, '',
            v_added || ' code(s) created'
              || case when coalesce(p_note, '') <> '' then ' — ' || p_note else '' end);
  end if;
end;
$$;

revoke all on function public.admin_promo_create(text[], text) from public, anon;
grant execute on function public.admin_promo_create(text[], text) to authenticated;

create or replace function public.admin_promo_revoke(p_sha256 text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_email text := '';
  v_code text;
  v_redeemed boolean := false;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select coalesce(au.email, '') into v_email
    from auth.users au where au.id = v_actor;

  delete from public.promo_codes pc
   where pc.sha256 = p_sha256
  returning pc.code, (pc.redeemed_at is not null) into v_code, v_redeemed;

  -- The clear code never enters the log; the hash prefix is enough to trace it.
  insert into public.admin_audit_log
    (actor, actor_email, action, target_user_id, target_name, detail)
  values (v_actor, coalesce(v_email, ''), 'promo.revoke', null, '',
          case when v_code is null
               then 'unknown hash ' || left(coalesce(p_sha256, ''), 12)
               else 'hash ' || left(p_sha256, 12)
                    || case when v_redeemed then ' (was redeemed)' else ' (unused)' end
          end);
end;
$$;

revoke all on function public.admin_promo_revoke(text) from public, anon;
grant execute on function public.admin_promo_revoke(text) to authenticated;

-- 5. Audit list ---------------------------------------------------------------
create or replace function public.admin_audit_list(p_limit int default 30)
returns table (
  id bigint,
  actor text,
  action text,
  target_user_id uuid,
  target_name text,
  detail text,
  created_at timestamptz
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
    select l.id,
           coalesce(nullif(l.actor_email, ''), l.actor::text, '') as actor,
           l.action,
           l.target_user_id,
           l.target_name,
           l.detail,
           l.created_at
      from public.admin_audit_log l
     order by l.created_at desc, l.id desc
     limit greatest(1, least(coalesce(p_limit, 30), 500));
end;
$$;

revoke all on function public.admin_audit_list(int) from public, anon;
grant execute on function public.admin_audit_list(int) to authenticated;

-- 6. Ping ---------------------------------------------------------------------
-- The Server tab's "Supabase reachable · 120 ms" row: same guard as everything
-- else, so it also proves the admin session itself still works.
create or replace function public.admin_ping()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return jsonb_build_object('server_time', now());
end;
$$;

revoke all on function public.admin_ping() from public, anon;
grant execute on function public.admin_ping() to authenticated;

-- 7. admin_set_subscription now leaves a trace --------------------------------
-- Same signature and same plan semantics as 0002 (`admin_grant` / `manual`);
-- the only addition is the audit row. Grants are kept as they were.
create or replace function public.admin_set_subscription(
  p_user uuid,
  p_active boolean,
  p_expires_at timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_email text := '';
  v_name text := '';
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select coalesce(au.email, '') into v_email
    from auth.users au where au.id = v_actor;
  select coalesce(p.display_name, '') into v_name
    from public.profiles p where p.id = p_user;

  insert into public.subscriptions
    (user_id, plan_id, platform, is_active, expires_at, updated_at)
  values (p_user, 'admin_grant', 'manual', p_active, p_expires_at, now())
  on conflict (user_id) do update
    set is_active = p_active, expires_at = p_expires_at,
        platform = 'manual', updated_at = now();

  insert into public.admin_audit_log
    (actor, actor_email, action, target_user_id, target_name, detail)
  values (v_actor, coalesce(v_email, ''),
          case when p_active then 'premium.grant' else 'premium.revoke' end,
          p_user, coalesce(v_name, ''),
          'active=' || p_active::text
            || '; plan=admin_grant; platform=manual; expires_at='
            || coalesce(p_expires_at::text, 'never'));
end;
$$;

revoke all on function public.admin_set_subscription(uuid, boolean, timestamptz)
  from public, anon;
grant execute on function public.admin_set_subscription(uuid, boolean, timestamptz)
  to authenticated;

notify pgrst, 'reload schema';
