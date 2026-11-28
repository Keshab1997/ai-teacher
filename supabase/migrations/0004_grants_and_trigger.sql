-- AI Teacher — grants, the new-user trigger, and RLS prerequisites
--
-- Why this file exists: on a fresh Supabase project, RLS policies alone are not
-- enough — the `anon` / `authenticated` roles also need table privileges.
-- Without these grants PostgREST answers `42501 permission denied`, even though
-- the policies look correct. Applied to project `juiyiicxicjghbeoacff`.
--
-- Everything here is idempotent, so re-running it is safe.

-- 1. Schema usage ------------------------------------------------------------
grant usage on schema public to anon, authenticated;

-- 2. Table privileges (RLS still decides which rows are visible) --------------
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.study_pages to authenticated;
grant select on public.subscriptions to authenticated;
grant select, insert on public.ai_usage to authenticated;
grant select on public.app_config to anon, authenticated;
grant select, insert, update, delete on public.promo_codes to authenticated;
grant usage on sequence public.ai_usage_id_seq to authenticated;

-- 3. One profile row per new auth user (anonymous students included) ---------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id) values (new.id) on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 4. The Edge Functions run as `service_role`, which is NOT in the `public`
--    group we revoked from — so grant it explicitly, or `explain` fails with
--    `permission denied for function is_premium`.
grant execute on function public.is_premium(uuid) to service_role, postgres;
grant execute on function public.is_admin(uuid) to service_role, postgres;
grant execute on function public.redeem_promo(text) to service_role;
grant execute on function public.delete_own_account() to service_role;
grant execute on function public.admin_stats() to service_role;
grant execute on function public.admin_list_users(int) to service_role;
grant execute on function public.admin_set_subscription(uuid, boolean, timestamptz)
  to service_role;
grant execute on function public.admin_dashboard() to service_role;
grant execute on function public.admin_users_page(text, int, int) to service_role;
grant execute on function public.admin_list_subscriptions(boolean, int) to service_role;
grant execute on function public.admin_usage_daily(int) to service_role;
grant execute on function public.admin_usage_top_users(int, int) to service_role;
