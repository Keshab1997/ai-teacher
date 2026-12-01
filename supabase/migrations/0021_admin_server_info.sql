-- AI Teacher — admin_server_info(): what is this database running?
--
-- The console's Server tab can prove *reachability* (`admin_ping()`) but not
-- *currency*: a project that still has 0020 applied looks perfectly healthy
-- while the build expects 0021, and a project ahead of the build hides it too.
-- This RPC answers the schema question directly, in one round trip:
--
--   server_time               now()
--   latest_migration_version  newest supabase_migrations.schema_migrations.version
--   latest_migration_name     … .name for that same row
--   migrations_applied        how many migrations this database has recorded
--   postgres_major            server_version_num / 10000 (17 on the live project)
--   console_bundle            'v2' — the RPC bundle 0020 shipped
--
-- `supabase_migrations` exists on Supabase and is absent on pglite and most
-- self-hosted installs, where reading it would be a hard error. It is therefore
-- read through EXECUTE and only when `to_regclass()` says it is there: a
-- database without it gets nulls / 0 and the row still renders.
--
-- House rules (same as 0002/0003/0020): security definer, search_path pinned,
-- is_admin() guard first (SQLSTATE 42501), revoked from public/anon, granted to
-- authenticated only. Idempotent: safe to apply twice.
--
-- Check: PGLITE_MODULE=… node tool/test_admin_console_v2.mjs   (isolated engine,
-- never a live project) — see supabase/tests/admin_console_v2_fixture.sql.

create or replace function public.admin_server_info()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_latest_version text;
  v_latest_name text;
  v_applied int := 0;
  v_pg_major int := (current_setting('server_version_num')::int / 10000);
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  if to_regclass('supabase_migrations.schema_migrations') is not null then
    execute 'select count(*)::int from supabase_migrations.schema_migrations'
      into v_applied;
    execute 'select version, name from supabase_migrations.schema_migrations '
            'order by version desc limit 1'
      into v_latest_version, v_latest_name;
  end if;

  return jsonb_build_object(
    'server_time', now(),
    'latest_migration_version', v_latest_version,
    'latest_migration_name', v_latest_name,
    'migrations_applied', coalesce(v_applied, 0),
    'postgres_major', v_pg_major,
    'console_bundle', 'v2'
  );
end;
$$;

revoke all on function public.admin_server_info() from public, anon;
grant execute on function public.admin_server_info() to authenticated;

notify pgrst, 'reload schema';
