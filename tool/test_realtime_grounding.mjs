#!/usr/bin/env node
// Isolated PostgreSQL-engine tests for supabase/migrations/0022_realtime_grounding.sql,
// never a connection to a Supabase project.
//   npm install --prefix /var/tmp/admin-v2 @electric-sql/pglite@0.6.1
//   PGLITE_MODULE=file:///var/tmp/admin-v2/node_modules/@electric-sql/pglite/dist/index.js \
//     node tool/test_realtime_grounding.mjs
//
// What it proves: the three app_config columns arrive with safe defaults on an
// existing row and on a fresh insert; ai_search_cache is a service-role-only
// table (RLS on, no client grants: `authenticated` and `anon` are denied both
// SELECT and INSERT); the migration is idempotent.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const { PGlite } = await import(process.env.PGLITE_MODULE ?? '@electric-sql/pglite');
const db = new PGlite();
const root = new URL('../', import.meta.url);
const hash = (seed) => seed.repeat(64).slice(0, 64);

let count = 0;
async function test(name, fn) {
  await fn();
  count++;
  console.log(`PASS ${name}`);
}
const rows = async (sql) => (await db.query(sql)).rows;
const scalar = async (sql) => Object.values((await rows(sql))[0])[0];
/** Table privileges are revoked, so clients fail with 42501 (not an empty set). */
async function denied(sql) {
  await assert.rejects(() => db.query(sql), (error) => error.code === '42501');
}

try {
  await db.exec(`
    create role anon nologin;
    create role authenticated nologin;
    grant usage on schema public to anon, authenticated;
    -- The app_config shape tool/test_teacher_gate.mjs builds: the columns the
    -- teacher gate reads, and nothing from 0022 yet.
    create table public.app_config (
      id integer primary key,
      ai_enabled boolean,
      maintenance_mode boolean,
      free_scans_per_day integer,
      free_doubts_per_day integer
    );
    insert into public.app_config values (1, true, false, 1, 2);
  `);

  const migration = await readFile(
    new URL('supabase/migrations/0022_realtime_grounding.sql', root), 'utf8');
  await db.exec(migration);
  await db.exec(migration); // Idempotent: the Captain may re-run it.

  await test('app_config gains the three real-time columns with safe defaults', async () => {
    const columns = await rows(`
      select column_name, data_type, is_nullable, column_default
        from information_schema.columns
       where table_schema = 'public' and table_name = 'app_config'
         and column_name in ('realtime_search_enabled', 'board_calendar_bn', 'board_calendar_en')
       order by column_name`);
    assert.deepEqual(columns.map((column) => column.column_name),
      ['board_calendar_bn', 'board_calendar_en', 'realtime_search_enabled']);
    const byName = (name) => columns.find((column) => column.column_name === name);
    assert.equal(byName('realtime_search_enabled').data_type, 'boolean');
    assert.equal(byName('realtime_search_enabled').is_nullable, 'NO');
    assert.match(byName('realtime_search_enabled').column_default, /true/);
    for (const name of ['board_calendar_bn', 'board_calendar_en']) {
      assert.equal(byName(name).data_type, 'text');
      assert.equal(byName(name).is_nullable, 'NO');
      assert.match(byName(name).column_default, /''/);
    }
    // The row that existed before the migration took the defaults, and the
    // columns the teacher gate already reads are untouched.
    const existing = (await rows(`
      select realtime_search_enabled, board_calendar_bn, board_calendar_en, ai_enabled
        from public.app_config where id = 1`))[0];
    assert.equal(existing.realtime_search_enabled, true);
    assert.equal(existing.board_calendar_bn, '');
    assert.equal(existing.board_calendar_en, '');
    assert.equal(existing.ai_enabled, true);
  });

  await test('a row inserted without them still yields true / empty / empty', async () => {
    await db.exec('insert into public.app_config (id, ai_enabled) values (2, true)');
    const inserted = (await rows(`
      select realtime_search_enabled, board_calendar_bn, board_calendar_en
        from public.app_config where id = 2`))[0];
    assert.equal(inserted.realtime_search_enabled, true);
    assert.equal(inserted.board_calendar_bn, '');
    assert.equal(inserted.board_calendar_en, '');
    // An owner can still switch the search off and publish a calendar.
    await db.exec(`update public.app_config
                      set realtime_search_enabled = false,
                          board_calendar_bn = 'মাধ্যমিক: ২০ ফেব্রুয়ারি ২০২৭',
                          board_calendar_en = 'Madhyamik: 20 February 2027'
                    where id = 1`);
    const updated = (await rows(`
      select realtime_search_enabled, board_calendar_bn
        from public.app_config where id = 1`))[0];
    assert.equal(updated.realtime_search_enabled, false);
    assert.equal(updated.board_calendar_bn, 'মাধ্যমিক: ২০ ফেব্রুয়ারি ২০২৭');
  });

  await test('ai_search_cache has RLS on, no client grants and an index', async () => {
    assert.equal(await scalar(`
      select relrowsecurity from pg_class where oid = 'public.ai_search_cache'::regclass`),
    true);
    assert.equal(await scalar(`
      select count(*)::int from pg_policy
       where polrelid = 'public.ai_search_cache'::regclass`), 0,
    'RLS with no policies: only the service role gets through');
    assert.equal(await scalar(`
      select count(*)::int from pg_indexes
       where schemaname = 'public' and tablename = 'ai_search_cache'
         and indexname = 'ai_search_cache_fetched_at_idx'`), 1);
  });

  await test('the service role can store and read a cached search', async () => {
    await db.exec(`insert into public.ai_search_cache (query_hash, result)
      values ('${hash('a')}', '{"items":[{"title":"রুটিন","link":"https://n/1"}],"engine":"google_news_rss"}'::jsonb)`);
    const row = (await rows(`select query_hash, engine, result, fetched_at
                               from public.ai_search_cache where query_hash = '${hash('a')}'`))[0];
    assert.equal(row.engine, 'google_news_rss', 'engine defaults to the RSS reader');
    assert.equal(row.result.items[0].title, 'রুটিন');
    assert.ok(row.fetched_at instanceof Date, 'fetched_at defaults to now()');
    // The upsert the Edge Function uses for a second student asking the same thing.
    await db.exec(`insert into public.ai_search_cache (query_hash, engine, result)
      values ('${hash('a')}', 'google_news_rss', '{"items":[]}'::jsonb)
      on conflict (query_hash) do update set result = excluded.result, fetched_at = now()`);
    assert.equal(await scalar(`select count(*)::int from public.ai_search_cache`), 1);
  });

  await test('authenticated and anon cannot read or write the cache', async () => {
    await db.exec('set role authenticated;');
    await denied('select * from public.ai_search_cache');
    await denied(`insert into public.ai_search_cache (query_hash, result)
      values ('${hash('b')}', '{}'::jsonb)`);
    await denied('delete from public.ai_search_cache');
    await db.exec('reset role; set role anon;');
    await denied('select * from public.ai_search_cache');
    await denied(`insert into public.ai_search_cache (query_hash, result)
      values ('${hash('c')}', '{}'::jsonb)`);
    await db.exec('reset role;');
    // …and nothing leaked in while they tried.
    assert.equal(await scalar('select count(*)::int from public.ai_search_cache'), 1);
  });

  await test('re-applying 0022 keeps the cache rows and the owner settings', async () => {
    await db.exec(migration);
    assert.equal(await scalar('select count(*)::int from public.ai_search_cache'), 1);
    assert.equal(await scalar('select realtime_search_enabled from public.app_config where id = 1'), false);
    assert.equal(await scalar(`
      select count(*)::int from information_schema.columns
       where table_schema = 'public' and table_name = 'app_config'
         and column_name like 'board_calendar_%'`), 2);
  });

  console.log(`${count} isolated real-time grounding tests passed; no live rows used.`);
} finally {
  await db.close();
}
