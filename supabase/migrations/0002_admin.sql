-- AI Teacher — admin layer
-- Roles, runtime config, promo codes and the admin RPCs the console uses.
-- Every write path is guarded by is_admin(), so the Flutter admin console is a
-- convenience, not the security boundary.

-- 1. Roles on the existing profile table ------------------------------------
alter table public.profiles
  add column if not exists role text not null default 'student';

do $$
begin
  if not exists (
    select 1 from information_schema.constraint_column_usage
    where table_name = 'profiles' and constraint_name = 'profiles_role_check'
  ) then
    alter table public.profiles
      add constraint profiles_role_check check (role in ('student', 'admin'));
  end if;
end $$;

-- Promote the first admin by hand, once:
--   update public.profiles set role = 'admin' where id = '<uuid>';

-- 2. is_admin() — the single source of truth --------------------------------
create or replace function public.is_admin(p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = p_user and p.role = 'admin'
  );
$$;

revoke all on function public.is_admin(uuid) from public, anon;
grant execute on function public.is_admin(uuid) to authenticated;

-- 3. Runtime config (one row) ----------------------------------------------
create table if not exists public.app_config (
  id int primary key default 1 check (id = 1),
  welcome_video_url text not null default '',
  notice_en text not null default '',
  notice_bn text not null default '',
  free_scans_per_day int not null default 3 check (free_scans_per_day >= 0),
  free_doubts_per_day int not null default 2 check (free_doubts_per_day >= 0),
  maintenance_mode boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by text not null default ''
);

insert into public.app_config (id) values (1) on conflict (id) do nothing;

alter table public.app_config enable row level security;

-- Every signed-in (and anonymous) client may read the config …
drop policy if exists "read config" on public.app_config;
create policy "read config" on public.app_config
  for select using (true);

-- … but only an admin may write it, and only through the admin-config function
-- (service role bypasses RLS, so the function is the gate).
drop policy if exists "admin write config" on public.app_config;
create policy "admin write config" on public.app_config
  for update using (public.is_admin()) with check (public.is_admin());

-- 4. Promo codes ------------------------------------------------------------
create table if not exists public.promo_codes (
  sha256 text primary key,
  code text not null,
  note text not null default '',
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  redeemed_by uuid references auth.users (id) on delete set null,
  redeemed_at timestamptz
);

alter table public.promo_codes enable row level security;

drop policy if exists "admin manages promos" on public.promo_codes;
create policy "admin manages promos" on public.promo_codes
  for all using (public.is_admin()) with check (public.is_admin());

-- A student redeems by hash; the function marks it used atomically.
create or replace function public.redeem_promo(p_sha256 text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    return false;
  end if;
  update public.promo_codes
     set redeemed_by = v_user, redeemed_at = now()
   where sha256 = p_sha256
     and redeemed_at is null;
  if not found then
    return false;
  end if;
  insert into public.subscriptions (user_id, plan_id, platform, is_active)
  values (v_user, 'promo_vip', 'promo', true)
  on conflict (user_id) do update
    set plan_id = 'promo_vip', platform = 'promo', is_active = true,
        updated_at = now();
  return true;
end;
$$;

revoke all on function public.redeem_promo(text) from public, anon;
grant execute on function public.redeem_promo(text) to authenticated;

-- 5. Admin RPCs the console calls ------------------------------------------
create or replace function public.admin_stats()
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
    'premium_total', (select count(*) from public.subscriptions where is_active),
    'pages_total', (select count(*) from public.study_pages),
    'scans_today', (select count(*) from public.ai_usage where day = v_today and kind = 'scan'),
    'doubts_today', (select count(*) from public.ai_usage where day = v_today and kind = 'doubt'),
    'tokens_today', coalesce((
      select sum(tokens_prompt + tokens_output) from public.ai_usage where day = v_today
    ), 0)
  );
end;
$$;

revoke all on function public.admin_stats() from public, anon;
grant execute on function public.admin_stats() to authenticated;

create or replace function public.admin_list_users(p_limit int default 50)
returns table (
  id uuid,
  display_name text,
  class_level text,
  language text,
  created_at timestamptz,
  is_premium boolean,
  plan_id text,
  expires_at timestamptz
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
    select p.id, p.display_name, p.class_level, p.language, p.created_at,
           coalesce(public.is_premium(p.id), false) as is_premium,
           s.plan_id, s.expires_at
      from public.profiles p
      left join public.subscriptions s on s.user_id = p.id
     order by p.created_at desc
     limit greatest(1, least(p_limit, 500));
end;
$$;

revoke all on function public.admin_list_users(int) from public, anon;
grant execute on function public.admin_list_users(int) to authenticated;

-- Manual grant / revoke (complimentary premium, support refunds).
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
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  insert into public.subscriptions (user_id, plan_id, platform, is_active, expires_at, updated_at)
  values (p_user, 'admin_grant', 'manual', p_active, p_expires_at, now())
  on conflict (user_id) do update
    set is_active = p_active, expires_at = p_expires_at,
        platform = 'manual', updated_at = now();
end;
$$;

revoke all on function public.admin_set_subscription(uuid, boolean, timestamptz) from public, anon;
grant execute on function public.admin_set_subscription(uuid, boolean, timestamptz) to authenticated;
