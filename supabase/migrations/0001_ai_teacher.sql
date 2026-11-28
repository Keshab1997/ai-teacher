-- AI Teacher — Supabase schema
-- Run in the Supabase SQL editor (or `supabase db push`).
-- The client never trusts itself: entitlement + usage live here, and the
-- `explain` Edge Function reads this table before spending an AI token.

create extension if not exists "pgcrypto";

-- 1. Profile: one row per authenticated user (email/OTP or anonymous guest).
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  class_level text,
  language text not null default 'bn' check (language in ('bn', 'en')),
  created_at timestamptz not null default now()
);

-- 2. Subscription: written only by the `verify-purchase` / `verify-entitlement`
--    Edge Functions (service role). Never by the client.
create table if not exists public.subscriptions (
  user_id uuid primary key references auth.users (id) on delete cascade,
  plan_id text not null,
  platform text not null default 'play' check (platform in ('play', 'promo', 'manual')),
  purchase_token text,
  is_active boolean not null default true,
  expires_at timestamptz,
  updated_at timestamptz not null default now()
);

-- 3. Saved study pages (mirror of the on-device ScanStore, for cross-device sync).
create table if not exists public.study_pages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null default '',
  subject text not null default '',
  source text not null default 'scan' check (source in ('scan', 'pdf')),
  page_number int,
  extracted_text text not null default '',
  explanation text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists study_pages_user_created_idx
  on public.study_pages (user_id, created_at desc);

-- 4. AI usage ledger: free-tier metering that a patched client cannot reset.
create table if not exists public.ai_usage (
  id bigserial primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('scan', 'doubt')),
  day date not null default (now() at time zone 'utc')::date,
  tokens_prompt int not null default 0,
  tokens_output int not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists ai_usage_user_day_idx
  on public.ai_usage (user_id, day, kind);

-- 5. Row Level Security ------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.subscriptions enable row level security;
alter table public.study_pages enable row level security;
alter table public.ai_usage enable row level security;

drop policy if exists "own profile" on public.profiles;
create policy "own profile" on public.profiles
  for all using (auth.uid() = id) with check (auth.uid() = id);

-- Read-only for the owner: writes happen through the service role only.
drop policy if exists "read own subscription" on public.subscriptions;
create policy "read own subscription" on public.subscriptions
  for select using (auth.uid() = user_id);

drop policy if exists "own pages" on public.study_pages;
create policy "own pages" on public.study_pages
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "read own usage" on public.ai_usage;
create policy "read own usage" on public.ai_usage
  for select using (auth.uid() = user_id);

-- 6. Helper used by the `explain` function: is this user paid right now?
create or replace function public.is_premium(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.subscriptions s
    where s.user_id = p_user
      and s.is_active
      and (s.expires_at is null or s.expires_at > now())
  );
$$;

revoke all on function public.is_premium(uuid) from public, anon, authenticated;

-- 7. Play Store account-deletion support (required by Google Play policy).
create or replace function public.delete_own_account()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from auth.users where id = auth.uid();
end;
$$;

grant execute on function public.delete_own_account() to authenticated;
