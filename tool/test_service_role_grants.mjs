#!/usr/bin/env node
// Isolated PostgreSQL-engine tests for 0024 (subscriptions grant) and 0025
// (admin_recent_ai_requests), never a connection to a Supabase project.
//   npm install --prefix /var/tmp/admin-v2 @electric-sql/pglite@0.6.1
//   PGLITE_MODULE=file:///var/tmp/admin-v2/node_modules/@electric-sql/pglite/dist/index.js \
//     node tool/test_service_role_grants.mjs
//
// Why this file exists: this project grants service_role no default table
// privileges, so an Edge Function that reads a table nobody granted fails at the
// first query — Play verification answered `verification_storage_unavailable`
// before Google Play was even asked (0024), and the search cache silently stayed
// empty (0023). Case 2 below reads the Edge Function sources and checks every
// table they touch, so the next missing grant fails here instead of in
// production.
//
// It boots a Supabase-shaped database, applies EVERY migration in order, then
// asserts privileges, scans the functions, and exercises the new RPC.
import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';

const MODULE = process.env.PGLITE_MODULE ?? '@electric-sql/pglite';
const { PGlite } = await import(MODULE);

// pgcrypto is a contrib module in PGlite (0001 creates the extension).
let extensions = {};
try {
  const specifier = process.env.PGLITE_MODULE
    ? new URL('contrib/pgcrypto.js', new URL('.', process.env.PGLITE_MODULE)).href
    : '@electric-sql/pglite/contrib/pgcrypto';
  extensions = { pgcrypto: (await import(specifier)).pgcrypto };
} catch {
  extensions = {};
}
const db = new PGlite({ extensions });

const root = new URL('../', import.meta.url);
const MIGRATIONS = new URL('supabase/migrations/', root);
const FUNCTIONS = new URL('supabase/functions/', root);

const ADMIN = '10000000-0000-4000-8000-000000000003';
const STUDENT = '10000000-0000-4000-8000-000000000001';
const OLD_REQUEST = '20000000-0000-4000-8000-000000000010';
const NEW_REQUEST = '20000000-0000-4000-8000-000000000011';
const OLDER_REQUEST = '20000000-0000-4000-8000-000000000012';

let passed = 0;
let failed = 0;
async function test(name, fn) {
  try {
    await fn();
    passed++;
    console.log(`PASS ${name}`);
  } catch (error) {
    failed++;
    console.log(`FAIL ${name}\n     ${error.message.split('\n').join('\n     ')}`);
  }
}
const rows = async (sql) => (await db.query(sql)).rows;
const scalar = async (sql) => Object.values((await rows(sql))[0])[0];
const num = (value) => Number(value);
/** A client that lacks the grant fails with 42501, not with an empty result. */
async function denied(sql) {
  await assert.rejects(() => db.query(sql), (error) => error.code === '42501');
}
async function as(role, id = '') {
  await db.exec(`reset role; set request.jwt.claim.sub = '${id}'; set role ${role};`);
}
const resetRole = () => db.exec('reset role;');

// 1. A Supabase-shaped database, then every migration in order --------------
await db.exec(`
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create schema extensions;
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
  $$;
  create table auth.users (id uuid primary key, email text);
  grant usage on schema auth, public, extensions to anon, authenticated, service_role;
  grant execute on function auth.uid() to anon, authenticated, service_role;
`);

const migrationFiles = (await readdir(MIGRATIONS)).filter((name) => name.endsWith('.sql')).sort();
for (const name of migrationFiles) {
  const sql = await readFile(new URL(name, MIGRATIONS), 'utf8');
  await db.exec(sql); // A broken migration fails the whole run, loudly.
}
console.log(`applied ${migrationFiles.length} migrations (0001 → ${migrationFiles.at(-1)})`);

// 2. Privileges -------------------------------------------------------------
await test('service_role can read and update subscriptions (0024)', async () => {
  assert.equal(await scalar(
    "select has_table_privilege('service_role','public.subscriptions','select')"), true,
  'verify-purchase reads the row before asking Play');
  assert.equal(await scalar(
    "select has_table_privilege('service_role','public.subscriptions','update')"), true,
  'a revoked receipt is written back');
  // Nothing extra leaked to the clients.
  assert.equal(await scalar(
    "select has_table_privilege('anon','public.subscriptions','select')"), false);
  assert.equal(await scalar(
    "select has_table_privilege('authenticated','public.subscriptions','update')"), false);
});

await test('every table an Edge Function touches lets service_role write', async () => {
  for (const table of ['ai_search_cache', 'app_config', 'teacher_ai_requests']) {
    for (const privilege of ['select', 'insert', 'update']) {
      assert.equal(
        await scalar(`select has_table_privilege('service_role','public.${table}','${privilege}')`),
        true,
        `service_role needs ${privilege} on ${table} (0023)`,
      );
    }
  }
});

// 3. Regression scan over the Edge Function sources -------------------------
async function functionSources(dirUrl = FUNCTIONS) {
  const found = [];
  for (const entry of await readdir(dirUrl, { withFileTypes: true })) {
    const url = new URL(`${entry.name}${entry.isDirectory() ? '/' : ''}`, dirUrl);
    if (entry.isDirectory()) {
      found.push(...(await functionSources(url)));
    } else if (entry.name.endsWith('.ts') && !entry.name.endsWith('_test.ts')) {
      found.push(url);
    }
  }
  return found;
}

await test('every .from() table in a service-role function has a select grant', async () => {
  const sources = await functionSources();
  const tables = new Map(); // table -> files that use it
  for (const url of sources) {
    const source = await readFile(url, 'utf8');
    if (!source.includes('SUPABASE_SERVICE_ROLE_KEY')) continue;
    for (const match of source.matchAll(/\.from\(\s*['"]([a-z_][a-z0-9_]*)['"]\s*\)/gi)) {
      const file = url.pathname.split('/supabase/functions/')[1];
      tables.set(match[1], [...(tables.get(match[1]) ?? []), file]);
    }
  }
  assert.ok(tables.size > 0, 'the scan found service-role functions at all');
  for (const [table, files] of tables) {
    assert.equal(await scalar(`select to_regclass('public.${table}') is not null`), true,
      `public.${table} is read by ${files.join(', ')} but no migration creates it`);
    assert.equal(
      await scalar(`select has_table_privilege('service_role','public.${table}','select')`),
      true,
      `service_role has no select grant on public.${table} (used by ${files.join(', ')})`,
    );
  }
  // The tables this batch is about must be in that set, or the scan went blind.
  for (const table of ['subscriptions', 'app_config', 'ai_search_cache', 'admin_audit_log']) {
    assert.ok(tables.has(table), `expected the scan to see public.${table}`);
  }
});

// 4. admin_recent_ai_requests (0025) ----------------------------------------
await db.exec(`
  -- 0004's on_auth_user_created trigger creates the profile rows; only the
  -- display name and the admin role need setting afterwards.
  insert into auth.users (id, email) values
    ('${ADMIN}', 'owner@example.test'),
    ('${STUDENT}', 'student@example.test');
  update public.profiles set display_name = 'Trusted admin', role = 'admin' where id = '${ADMIN}';
  update public.profiles set display_name = 'Ayesha Rahman' where id = '${STUDENT}';
  insert into public.teacher_ai_requests
    (request_id, user_id, study_id, action, meter, units, input_hash, status, response, created_at)
  values
    ('${OLD_REQUEST}', '${STUDENT}', '20000000-0000-4000-8000-000000000020', 'doubt', 'doubt', 1,
     repeat('a', 64), 'succeeded',
     '{"text":"রুটিন","grounded":true,"sources":6,"provider":"google","latency_ms":6100}'::jsonb,
     now() - interval '2 minutes'),
    ('${NEW_REQUEST}', '${STUDENT}', '20000000-0000-4000-8000-000000000021', 'scan', 'scan', 1,
     repeat('b', 64), 'reserved', null, now());
`);

await test('the RPC refuses anon and non-admins with 42501', async () => {
  await as('anon');
  await denied('select * from public.admin_recent_ai_requests()');
  await as('authenticated', STUDENT);
  await denied('select * from public.admin_recent_ai_requests()');
  await resetRole();
});

await test('an admin sees the settled answer, not the reserved row', async () => {
  await as('authenticated', ADMIN);
  const list = await rows('select * from public.admin_recent_ai_requests()');
  assert.equal(list.length, 1, 'the in-flight reservation is excluded');
  const row = list[0];
  // The Dart contract: AdminAiRequest.fromJson reads exactly these keys.
  assert.deepEqual(Object.keys(row).sort(), [
    'action', 'created_at', 'display_name', 'grounded', 'latency_ms', 'provider',
    'sources', 'status', 'user_id',
  ]);
  assert.equal(row.user_id, STUDENT);
  assert.equal(row.display_name, 'Ayesha Rahman');
  assert.equal(row.action, 'doubt');
  assert.equal(row.status, 'succeeded');
  assert.equal(row.grounded, true);
  assert.equal(row.sources, 6);
  assert.equal(row.provider, 'google');
  assert.equal(row.latency_ms, 6100);
  assert.ok(row.created_at instanceof Date);
  await resetRole();
});

await test('p_limit is clamped: 0 still returns a row, null means the default', async () => {
  await as('authenticated', ADMIN);
  assert.equal((await rows('select * from public.admin_recent_ai_requests(0)')).length, 1);
  assert.equal((await rows('select * from public.admin_recent_ai_requests(null)')).length, 1);
  assert.equal((await rows('select * from public.admin_recent_ai_requests(500)')).length, 1);
  await resetRole();
});

await test('newest first, and a non-numeric response field degrades to null', async () => {
  await db.exec(`
    insert into public.teacher_ai_requests
      (request_id, user_id, study_id, action, meter, units, input_hash, status, response, created_at)
    values
      ('${OLDER_REQUEST}', '${STUDENT}', '20000000-0000-4000-8000-000000000022', 'inspect',
       'scan', 0, repeat('c', 64), 'failed',
       '{"grounded":false,"sources":"many","latency_ms":"slow"}'::jsonb,
       now() - interval '1 day');`);
  await as('authenticated', ADMIN);
  const list = await rows('select * from public.admin_recent_ai_requests(20)');
  assert.equal(list.length, 2);
  assert.equal(list[0].status, 'succeeded', 'the newer settled row comes first');
  assert.equal(list[1].status, 'failed');
  assert.equal(list[1].grounded, false);
  assert.equal(list[1].sources, null, 'a non-numeric sources count is null, not an error');
  assert.equal(list[1].latency_ms, null);
  assert.equal(list[1].provider, '', 'a missing provider reads as empty text');
  assert.equal((await rows('select * from public.admin_recent_ai_requests(1)')).length, 1);
  await resetRole();
});

await test('0024 and 0025 are idempotent', async () => {
  for (const name of ['0024_subscriptions_service_grant.sql', '0025_admin_recent_ai_requests.sql']) {
    const sql = await readFile(new URL(name, MIGRATIONS), 'utf8');
    await db.exec(sql);
    await db.exec(sql);
  }
  assert.equal(await scalar(
    "select has_table_privilege('service_role','public.subscriptions','select')"), true);
  await as('authenticated', ADMIN);
  assert.equal((await rows('select * from public.admin_recent_ai_requests()')).length, 2);
  await resetRole();
});

await db.close();
console.log(`ok ${passed}/${passed + failed}`);
if (failed > 0) process.exit(1);
