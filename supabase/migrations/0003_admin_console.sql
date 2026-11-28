-- AI Teacher — admin console data layer: users, subscriptions, AI usage
-- Every function is `security definer` and starts with an is_admin() guard, so
-- the Flutter console can only ever read aggregate/admin data that the server
-- decided to hand over. A patched client gains nothing.

-- 1. Users list (searchable, with usage + plan at a glance) -------------------
create or replace function public.admin_users_page(
  p_query text default '',
  p_limit int default 100,
  p_offset int default 0
)
returns table (
  id uuid,
  display_name text,
  class_level text,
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
  v_today date := (now() at time zone 'utc')::date;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
    select p.id,
           coalesce(p.display_name, ''),
           coalesce(p.class_level, ''),
           p.language,
           p.created_at,
           coalesce(public.is_premium(p.id), false) as is_premium,
           s.plan_id,
           s.platform,
           s.expires_at,
           (select count(*) from public.study_pages sp where sp.user_id = p.id),
           (select count(*) from public.ai_usage u
             where u.user_id = p.id and u.kind = 'scan'
               and u.day > v_today - 30),
           (select count(*) from public.ai_usage u
             where u.user_id = p.id and u.kind = 'doubt'
               and u.day > v_today - 30),
           coalesce((select sum(u.tokens_prompt + u.tokens_output)
                       from public.ai_usage u
                      where u.user_id = p.id and u.day > v_today - 30), 0),
           (select max(u.created_at) from public.ai_usage u where u.user_id = p.id)
      from public.profiles p
      left join public.subscriptions s on s.user_id = p.id
     where v_query is null
        or p.id::text ilike '%' || v_query || '%'
        or coalesce(p.display_name, '') ilike '%' || v_query || '%'
        or coalesce(p.class_level, '') ilike '%' || v_query || '%'
     order by p.created_at desc
     limit greatest(1, least(p_limit, 500))
    offset greatest(0, p_offset);
end;
$$;

revoke all on function public.admin_users_page(text, int, int) from public, anon;
grant execute on function public.admin_users_page(text, int, int) to authenticated;

-- 2. Subscriptions list -------------------------------------------------------
create or replace function public.admin_list_subscriptions(
  p_only_active boolean default false,
  p_limit int default 200
)
returns table (
  user_id uuid,
  display_name text,
  plan_id text,
  platform text,
  is_active boolean,
  still_valid boolean,
  expires_at timestamptz,
  updated_at timestamptz,
  has_purchase_token boolean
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
    select s.user_id,
           coalesce(p.display_name, ''),
           s.plan_id,
           s.platform,
           s.is_active,
           (s.is_active and (s.expires_at is null or s.expires_at > now())) as still_valid,
           s.expires_at,
           s.updated_at,
           (s.purchase_token is not null and s.purchase_token <> '') as has_purchase_token
      from public.subscriptions s
      left join public.profiles p on p.id = s.user_id
     where not p_only_active
        or (s.is_active and (s.expires_at is null or s.expires_at > now()))
     order by s.updated_at desc
     limit greatest(1, least(p_limit, 500));
end;
$$;

revoke all on function public.admin_list_subscriptions(boolean, int)
  from public, anon;
grant execute on function public.admin_list_subscriptions(boolean, int)
  to authenticated;

-- 3. AI usage per day (last N days, gaps filled with zeros) -------------------
create or replace function public.admin_usage_daily(p_days int default 14)
returns table (
  day date,
  scans bigint,
  doubts bigint,
  tokens_prompt bigint,
  tokens_output bigint,
  users bigint
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_days int := greatest(1, least(p_days, 180));
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
    select d.day::date,
           coalesce(count(u.id) filter (where u.kind = 'scan'), 0),
           coalesce(count(u.id) filter (where u.kind = 'doubt'), 0),
           coalesce(sum(u.tokens_prompt), 0),
           coalesce(sum(u.tokens_output), 0),
           coalesce(count(distinct u.user_id), 0)
      from generate_series(
             (now() at time zone 'utc')::date - (v_days - 1),
             (now() at time zone 'utc')::date,
             interval '1 day'
           ) as d(day)
      left join public.ai_usage u on u.day = d.day::date
     group by d.day
     order by d.day;
end;
$$;

revoke all on function public.admin_usage_daily(int) from public, anon;
grant execute on function public.admin_usage_daily(int) to authenticated;

-- 4. Heaviest AI users (cost control) ----------------------------------------
create or replace function public.admin_usage_top_users(
  p_days int default 7,
  p_limit int default 10
)
returns table (
  user_id uuid,
  display_name text,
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
  v_days int := greatest(1, least(p_days, 180));
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
    select u.user_id,
           coalesce(p.display_name, ''),
           coalesce(public.is_premium(u.user_id), false),
           count(*) filter (where u.kind = 'scan'),
           count(*) filter (where u.kind = 'doubt'),
           coalesce(sum(u.tokens_prompt + u.tokens_output), 0)
      from public.ai_usage u
      left join public.profiles p on p.id = u.user_id
     where u.day > (now() at time zone 'utc')::date - v_days
     group by u.user_id, p.display_name
     order by 6 desc
     limit greatest(1, least(p_limit, 100));
end;
$$;

revoke all on function public.admin_usage_top_users(int, int) from public, anon;
grant execute on function public.admin_usage_top_users(int, int) to authenticated;

-- 5. One-call dashboard for the Overview tab ---------------------------------
create or replace function public.admin_dashboard()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := (now() at time zone 'utc')::date;
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'users_total', (select count(*) from public.profiles),
    'users_new_7d', (select count(*) from public.profiles where created_at > now() - interval '7 days'),
    'premium_total', (select count(*) from public.subscriptions
                       where is_active and (expires_at is null or expires_at > now())),
    'promo_total', (select count(*) from public.subscriptions where platform = 'promo' and is_active),
    'pages_total', (select count(*) from public.study_pages),
    'scans_today', (select count(*) from public.ai_usage where day = v_today and kind = 'scan'),
    'doubts_today', (select count(*) from public.ai_usage where day = v_today and kind = 'doubt'),
    'tokens_today', coalesce((select sum(tokens_prompt + tokens_output)
                                from public.ai_usage where day = v_today), 0),
    'tokens_7d', coalesce((select sum(tokens_prompt + tokens_output)
                             from public.ai_usage where day > v_today - 7), 0),
    'active_users_7d', coalesce((select count(distinct user_id) from public.ai_usage
                                  where day > v_today - 7), 0)
  );
end;
$$;

revoke all on function public.admin_dashboard() from public, anon;
grant execute on function public.admin_dashboard() to authenticated;
