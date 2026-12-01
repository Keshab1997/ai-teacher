#!/usr/bin/env node
// Isolated PostgreSQL-engine tests for supabase/migrations/0020_admin_console_v2.sql
// and 0021_admin_server_info.sql, never a connection to a Supabase project. The fixture (supabase/tests/
// admin_console_v2_fixture.sql) builds a throwaway project: three client roles,
// `auth.users` with emails, the app tables and `is_admin()`.
//
//   npm install --prefix /var/tmp/admin-v2 @electric-sql/pglite@0.6.1
//   PGLITE_MODULE=file:///var/tmp/admin-v2/node_modules/@electric-sql/pglite/dist/index.js \
//     node tool/test_admin_console_v2.mjs
//
// What it proves: the migration is idempotent; anon cannot execute a single
// admin RPC; a signed-in non-admin gets `not_admin` (42501) from every one; an
// admin gets the exact §6 column contract (email/role/board, sort, id-prefix
// search, activity with sign-ups, promo create→list→revoke, audit trail from
// admin_set_subscription, ping).
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';

const MODULE = process.env.PGLITE_MODULE ?? '@electric-sql/pglite';
const { PGlite } = await import(MODULE);

// 0020 hashes promo codes with pgcrypto. PGlite ships contrib extensions as
// separate modules and only installs them when registered, so register it when
// PGLITE_MODULE is a file URL; elsewhere the default export is enough.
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
const ADMIN = '10000000-0000-4000-8000-000000000003';
const AYESHA = '10000000-0000-4000-8000-000000000001';
const BIKASH = '10000000-0000-4000-8000-000000000002';
const CHITRA = '10000000-0000-4000-8000-000000000004';

// Every RPC the console calls, as the client would call it.
const RPC_CALLS = {
  admin_users_page: "select * from public.admin_users_page('', 10, 0, 'newest')",
  admin_usage_top_users: 'select * from public.admin_usage_top_users(7, 10)',
  admin_recent_activity: 'select * from public.admin_recent_activity(20)',
  admin_promo_list: 'select * from public.admin_promo_list(50)',
  admin_promo_create: "select public.admin_promo_create(array['AIT-AAAA-0001'], 'x')",
  admin_promo_revoke: "select public.admin_promo_revoke('deadbeef')",
  admin_audit_list: 'select * from public.admin_audit_list(30)',
  admin_ping: 'select public.admin_ping()',
  admin_server_info: 'select public.admin_server_info()',
  admin_set_subscription:
    `select public.admin_set_subscription('${BIKASH}', true, null)`,
};
const RPC_NAMES = Object.keys(RPC_CALLS);

let count = 0;
async function test(name, fn) {
  await fn();
  count++;
  console.log(`PASS ${name}`);
}
const rows = async (sql) => (await db.query(sql)).rows;
const scalar = async (sql) => Object.values((await rows(sql))[0])[0];
const num = (value) => Number(value);
const sha256 = (text) => createHash('sha256').update(text, 'utf8').digest('hex');

async function as(role, id = '') {
  await db.exec(
    `reset role; set request.jwt.claim.sub = '${id}'; set role ${role};`);
}
const asAnon = () => as('anon');
const asStudent = () => as('authenticated', AYESHA);
const asAdmin = () => as('authenticated', ADMIN);
const resetRole = () => db.exec('reset role;');
/** The RPC must refuse with SQLSTATE 42501 (`not_admin` or no grant). */
async function denied(sql) {
  await assert.rejects(() => db.query(sql), (error) => error.code === '42501');
}

try {
  await db.exec(
    await readFile(new URL('supabase/tests/admin_console_v2_fixture.sql', root), 'utf8'));
  const migration =
    await readFile(new URL('supabase/migrations/0020_admin_console_v2.sql', root), 'utf8');
  const serverInfoMigration =
    await readFile(new URL('supabase/migrations/0021_admin_server_info.sql', root), 'utf8');
  await db.exec(migration);
  await db.exec(migration); // Reapplication must not duplicate or broaden anything.
  await db.exec(serverInfoMigration);
  await db.exec(serverInfoMigration); // 0021 is idempotent too.

  await test('migration is idempotent and every admin_* function is a pinned definer', async () => {
    const fns = await rows(`
      select p.proname, p.oid::regprocedure::text as signature,
             p.prosecdef, coalesce(p.proconfig, '{}'::text[]) as proconfig
        from pg_proc p join pg_namespace n on n.oid = p.pronamespace
       where n.nspname = 'public' and p.proname ~ '^admin_'`);
    assert.equal(fns.length, 10, 'ten admin RPCs shipped (0020 + 0021)');
    for (const fn of fns) {
      assert.equal(fn.prosecdef, true, `${fn.proname} must be security definer`);
      assert.ok(fn.proconfig.includes('search_path=public'),
        `${fn.proname} must pin search_path=public (got ${fn.proconfig})`);
      assert.equal(await scalar(
        `select has_function_privilege('anon','${fn.signature}','EXECUTE')`),
      false, `${fn.proname} must not be executable by anon`);
      assert.equal(await scalar(
        `select has_function_privilege('authenticated','${fn.signature}','EXECUTE')`),
      true, `${fn.proname} must be executable by authenticated`);
    }
    // Exactly one admin_users_page: the three-argument client call resolves to
    // the four-argument default, so no postgres/PostgREST ambiguity can exist.
    assert.equal(await scalar(
      "select count(*)::int from pg_proc where proname = 'admin_users_page'"), 1);
    // The two recreated functions keep the service_role grant 0004 gave them
    // (the DROP above would otherwise have silently removed it).
    for (const signature of [
      'public.admin_users_page(text,integer,integer,text)',
      'public.admin_usage_top_users(integer,integer)',
    ]) {
      assert.equal(await scalar(
        `select has_function_privilege('service_role','${signature}','EXECUTE')`), true,
      `${signature} keeps its service_role grant`);
    }
    // The hashing helper is not a client-callable surface.
    assert.equal(await scalar(
      "select has_function_privilege('anon','public.sha256_hex(text)','EXECUTE')"), false);
    assert.equal(await scalar(
      "select has_function_privilege('authenticated','public.sha256_hex(text)','EXECUTE')"), false);
  });

  await test('anon cannot execute any console function', async () => {
    await asAnon();
    for (const name of RPC_NAMES) await denied(RPC_CALLS[name]);
    await denied("select public.sha256_hex('abc')");
  });

  await test('signed-in non-admin gets not_admin (42501) from every function', async () => {
    await asStudent();
    for (const name of RPC_NAMES) await denied(RPC_CALLS[name]);
    assert.equal(await scalar(`select public.is_admin('${AYESHA}')`), false,
      'the fixture really is answering queries for this session');
  });

  // ---- users page v2 ------------------------------------------------------
  await asAdmin();
  const page = await rows("select * from public.admin_users_page('', 100, 0, 'newest')");
  const rowOf = (id) => page.find((row) => row.id === id);

  await test('users page returns the §6 columns for email/role/board', async () => {
    assert.equal(page.length, 4);
    assert.deepEqual(Object.keys(page[0]).sort(), [
      'board', 'class_level', 'created_at', 'display_name', 'doubts_30d', 'email',
      'expires_at', 'id', 'is_premium', 'language', 'last_active', 'pages_count',
      'plan_id', 'plan_platform', 'role', 'scans_30d', 'tokens_30d',
    ]);
    const ayesha = rowOf(AYESHA);
    assert.equal(ayesha.email, 'ayesha@example.com');
    assert.equal(ayesha.display_name, 'Ayesha Rahman');
    assert.equal(ayesha.role, 'student');
    assert.equal(ayesha.board, 'WBBSE');
    assert.equal(ayesha.class_level, '8');
    assert.equal(ayesha.language, 'bn');
    assert.equal(num(ayesha.scans_30d), 3);
    assert.equal(num(ayesha.doubts_30d), 1);
    assert.equal(num(ayesha.tokens_30d), 510);
    assert.equal(num(ayesha.pages_count), 2);
    assert.ok(ayesha.last_active instanceof Date);
    assert.equal(rowOf(ADMIN).role, 'admin');
    assert.equal(rowOf(ADMIN).email, 'keshabsarkar2018@gmail.com');
    const bikash = rowOf(BIKASH);
    assert.equal(bikash.is_premium, true);
    assert.equal(bikash.plan_id, 'ai_teacher_premium_monthly');
    assert.equal(bikash.plan_platform, 'play');
    assert.ok(bikash.expires_at instanceof Date);
    assert.equal(rowOf(CHITRA).email, 'chitra@example.com');
  });

  await test('the three-argument call still works and equals the newest sort', async () => {
    const three = await rows("select * from public.admin_users_page('', 100, 0)");
    const four = await rows("select * from public.admin_users_page('', 100, 0, 'newest')");
    assert.deepEqual(three.map((row) => row.id), four.map((row) => row.id));
    assert.deepEqual(four.map((row) => row.id), [CHITRA, BIKASH, AYESHA, ADMIN]);
  });

  await test('p_sort ai30d orders by tokens_30d desc', async () => {
    const sorted = await rows("select id, tokens_30d from public.admin_users_page('', 100, 0, 'ai30d')");
    const tokens = sorted.map((row) => num(row.tokens_30d));
    assert.deepEqual(tokens, [...tokens].sort((a, b) => b - a));
    assert.equal(sorted[0].id, AYESHA);
    assert.equal(tokens[0], 510);
  });

  await test('p_sort name orders case-blind by display_name', async () => {
    const sorted = await rows("select display_name from public.admin_users_page('', 100, 0, 'name')");
    const names = sorted.map((row) => row.display_name.toLowerCase());
    assert.deepEqual(names, [...names].sort());
    assert.equal(sorted[0].display_name, 'Ayesha Rahman');
  });

  await test('unknown p_sort falls back to newest, limit/offset page in order', async () => {
    const bogus = await rows("select id from public.admin_users_page('', 100, 0, 'bogus')");
    assert.deepEqual(bogus.map((row) => row.id), [CHITRA, BIKASH, AYESHA, ADMIN]);
    const secondPage = await rows("select id from public.admin_users_page('', 2, 2, 'newest')");
    assert.deepEqual(secondPage.map((row) => row.id), [AYESHA, ADMIN]);
  });

  await test('search matches name, email, class and the id prefix', async () => {
    const byName = await rows("select id from public.admin_users_page('chitra', 100, 0)");
    assert.deepEqual(byName.map((row) => row.id), [CHITRA]);
    const byEmail = await rows("select id from public.admin_users_page('bikash@example.com', 100, 0)");
    assert.deepEqual(byEmail.map((row) => row.id), [BIKASH]);
    const byClass = await rows("select id from public.admin_users_page('10', 100, 0)");
    assert.deepEqual(byClass.map((row) => row.id), [CHITRA]);
    // The id the console shows (`3F9C1E2A`) is the id it can search: dashes are
    // stripped and the prefix is matched, so a compact uuid finds one student.
    const compact = BIKASH.replace(/-/g, '');
    const byId = await rows(`select id from public.admin_users_page('${compact}', 100, 0)`);
    assert.deepEqual(byId.map((row) => row.id), [BIKASH]);
    const byUpperPrefix = await rows(
      `select id from public.admin_users_page('${compact.slice(0, 16).toUpperCase()}', 100, 0)`);
    assert.equal(byUpperPrefix.length, 4);
    const byDashedPrefix = await rows("select id from public.admin_users_page('1000-0000', 100, 0)");
    assert.equal(byDashedPrefix.length, 4);
    // A class number is valid hex, so one or two digits must stay a class
    // search instead of prefix-matching every uuid in the school.
    // (`8` still matches the admin's email, `…2018@gmail.com` - substring search
    // is deliberately fuzzy; what must not happen is four uuid prefix hits.)
    const byClassNumber = await rows("select id from public.admin_users_page('8', 100, 0)");
    assert.deepEqual(byClassNumber.map((row) => row.id).sort(), [AYESHA, ADMIN].sort());
    const noMatch = await rows("select id from public.admin_users_page('zzz-nobody', 100, 0)");
    assert.equal(noMatch.length, 0);
  });

  // ---- usage & activity ---------------------------------------------------
  await test('usage_top_users adds email and class_level, heaviest first', async () => {
    const top = await rows('select * from public.admin_usage_top_users(7, 10)');
    assert.deepEqual(Object.keys(top[0]).sort(), [
      'class_level', 'display_name', 'doubts', 'email', 'is_premium',
      'scans', 'tokens', 'user_id',
    ]);
    assert.equal(top[0].user_id, AYESHA);
    assert.equal(top[0].email, 'ayesha@example.com');
    assert.equal(top[0].class_level, '8');
    assert.equal(num(top[0].tokens), 510);
    assert.equal(num(top[0].scans), 3);
    assert.equal(num(top[0].doubts), 1);
    assert.equal(top[1].user_id, BIKASH);
  });

  await test('recent_activity mixes scans, doubts and a sign-up, newest first', async () => {
    const feed = await rows('select * from public.admin_recent_activity(20)');
    assert.deepEqual(Object.keys(feed[0]).sort(), [
      'created_at', 'display_name', 'email', 'is_premium', 'kind',
      'pages_count', 'subject', 'tokens', 'user_id',
    ]);
    const kinds = new Set(feed.map((row) => row.kind));
    assert.ok(kinds.has('signup'), 'sign-ups belong in the feed');
    assert.ok(kinds.has('scan'));
    assert.ok(kinds.has('doubt'));
    for (const row of feed) assert.ok(['scan', 'doubt', 'signup'].includes(row.kind));
    for (const row of feed) assert.equal(row.subject, '', 'subject is not recorded yet');
    const times = feed.map((row) => row.created_at.getTime());
    assert.deepEqual(times, [...times].sort((a, b) => b - a));
    assert.equal(feed[0].kind, 'signup');
    assert.equal(feed[0].user_id, CHITRA);
    assert.equal(feed[0].email, 'chitra@example.com');
    assert.equal(num(feed[0].tokens), 0);
    const signups = feed.filter((row) => row.kind === 'signup');
    assert.equal(signups.length, 4);
    const scan = feed.find((row) => row.kind === 'scan' && row.user_id === AYESHA);
    assert.equal(num(scan.tokens), 150, 'tokens = prompt + output');
    assert.equal(num(scan.pages_count), 1);
    const doubt = feed.find((row) => row.kind === 'doubt');
    assert.equal(num(doubt.pages_count), 0);
    assert.equal((await rows('select * from public.admin_recent_activity(3)')).length, 3);
  });

  // ---- promos -------------------------------------------------------------
  await test('promo create → list → revoke round trip', async () => {
    await db.query(
      "select public.admin_promo_create(array['AIT-4K2M-9QX1','AIT-7T3P-2ZW8',''], 'launch batch')");
    const list = await rows('select * from public.admin_promo_list(50)');
    assert.deepEqual(Object.keys(list[0]).sort(), [
      'code', 'created_at', 'created_by', 'note', 'redeemed_at', 'redeemed_by',
      'redeemed_by_name', 'sha256',
    ]);
    assert.equal(list.length, 2, 'blank codes are skipped');
    const code = list.find((row) => row.code === 'AIT-4K2M-9QX1');
    assert.ok(code);
    assert.equal(code.sha256, sha256('AIT-4K2M-9QX1'), 'sha256(digest) is the key');
    assert.equal(code.note, 'launch batch');
    assert.equal(code.created_by, ADMIN);
    assert.equal(code.redeemed_by, null);
    assert.equal(code.redeemed_by_name, '');
    assert.equal(code.redeemed_at, null);

    // Re-posting the same batch cannot duplicate or overwrite a code.
    await db.query("select public.admin_promo_create(array['AIT-4K2M-9QX1'], 'second try')");
    const again = await rows('select * from public.admin_promo_list(50)');
    assert.equal(again.length, 2);
    assert.equal(again.find((row) => row.code === 'AIT-4K2M-9QX1').note, 'launch batch');

    await db.query(`select public.admin_promo_revoke('${sha256('AIT-4K2M-9QX1')}')`);
    const after = await rows('select code from public.admin_promo_list(50)');
    assert.deepEqual(after.map((row) => row.code), ['AIT-7T3P-2ZW8']);
    // Revoking something that is already gone is a no-op, not an error.
    await db.query(`select public.admin_promo_revoke('${sha256('AIT-4K2M-9QX1')}')`);
    assert.equal((await rows('select * from public.admin_promo_list(50)')).length, 1);
  });

  // ---- subscription + audit trail ----------------------------------------
  await test('set_subscription grants premium and writes an audit row', async () => {
    await db.query(`select public.admin_set_subscription('${AYESHA}', true, now() + interval '90 days')`);
    assert.equal(await scalar(`select public.is_premium('${AYESHA}')`), true);

    const audit = await rows('select * from public.admin_audit_list(50)');
    assert.deepEqual(Object.keys(audit[0]).sort(), [
      'action', 'actor', 'created_at', 'detail', 'id', 'target_name', 'target_user_id',
    ]);
    const grant = audit.find(
      (row) => row.action === 'premium.grant' && row.target_user_id === AYESHA);
    assert.ok(grant, 'premium.grant is in the log');
    assert.equal(grant.actor, 'keshabsarkar2018@gmail.com');
    assert.equal(grant.target_name, 'Ayesha Rahman');
    assert.match(grant.detail, /active=true/);
    assert.match(grant.detail, /expires_at=/);
    assert.ok(grant.id !== null && grant.id !== undefined);
    const times = audit.map((row) => row.created_at.getTime());
    assert.deepEqual(times, [...times].sort((a, b) => b - a), 'newest first');
  });

  await test('set_subscription revoke, promo audit rows and limit', async () => {
    await db.query(`select public.admin_set_subscription('${AYESHA}', false, null)`);
    assert.equal(await scalar(`select public.is_premium('${AYESHA}')`), false);
    const audit = await rows('select * from public.admin_audit_list(50)');
    const revoke = audit.find(
      (row) => row.action === 'premium.revoke' && row.target_user_id === AYESHA);
    assert.ok(revoke);
    assert.match(revoke.detail, /expires_at=never/);
    assert.ok(audit.some((row) => row.action === 'promo.create'));
    assert.ok(audit.some((row) => row.action === 'promo.revoke'));
    assert.equal((await rows('select * from public.admin_audit_list(2)')).length, 2);
    assert.ok(audit.every((row) => row.actor === 'keshabsarkar2018@gmail.com'));
  });

  await test('the audit table stays unreadable to clients, even to an admin', async () => {
    // Revoked from anon/authenticated and RLS with no policies: the only read
    // path is admin_audit_list().
    await asAdmin();
    await denied('select * from public.admin_audit_log');
    await asAnon();
    await denied('select * from public.admin_audit_log');
  });

  // ---- server info (0021) -------------------------------------------------
  await test('server info: anon denied, non-admin 42501', async () => {
    await asAnon();
    await denied(RPC_CALLS.admin_server_info);
    await asStudent();
    await denied(RPC_CALLS.admin_server_info);
  });

  await test('server info reports the migration ledger, postgres and bundle', async () => {
    await asAdmin();
    const info = await scalar('select public.admin_server_info()');
    assert.equal(typeof info, 'object');
    // jsonb reorders keys, so compare the set, not the order.
    assert.deepEqual(Object.keys(info).sort(), [
      'console_bundle', 'latest_migration_name', 'latest_migration_version',
      'migrations_applied', 'postgres_major', 'server_time',
    ]);
    assert.equal(info.latest_migration_name, 'admin_console_v2');
    assert.equal(info.latest_migration_version, '20261201093048');
    assert.equal(num(info.migrations_applied), 3);
    // The live project is Postgres 17; this engine reports its own version, so
    // the formula (server_version_num / 10000) is what is asserted.
    const engineMajor = Math.floor(
      num(await scalar("select current_setting('server_version_num')")) / 10000);
    assert.equal(num(info.postgres_major), engineMajor);
    assert.ok(engineMajor >= 15);
    assert.equal(info.console_bundle, 'v2');
    const serverTime = new Date(info.server_time);
    assert.ok(!Number.isNaN(serverTime.getTime()));
    assert.ok(Math.abs(Date.now() - serverTime.getTime()) < 5 * 60 * 1000);
  });

  // ---- ping ---------------------------------------------------------------
  await test('ping returns the server clock', async () => {
    await asAdmin();
    const payload = await scalar('select public.admin_ping()');
    assert.equal(typeof payload, 'object');
    assert.deepEqual(Object.keys(payload), ['server_time']);
    const serverTime = new Date(payload.server_time);
    assert.ok(!Number.isNaN(serverTime.getTime()));
    assert.ok(Math.abs(Date.now() - serverTime.getTime()) < 5 * 60 * 1000);
  });

  // ---- third application, with data in the tables -------------------------
  await test('re-applying the migration keeps data, grants and the seed intact', async () => {
    await resetRole();
    await db.exec(migration);
    await asAdmin();
    const audit = await rows('select * from public.admin_audit_list(50)');
    assert.ok(audit.length >= 4, 'audit rows survived the re-run');
    assert.equal((await rows("select * from public.admin_users_page('', 100, 0)")).length, 4);
    assert.equal((await rows('select * from public.admin_promo_list(50)')).length, 1);
    await asAnon();
    await denied(RPC_CALLS.admin_ping);
  });

  await test('server info degrades to nulls/0 without a migration ledger', async () => {
    // pglite and self-hosted installs have no supabase_migrations schema: the
    // row must still render instead of raising 42P01.
    await resetRole();
    await db.exec('drop schema supabase_migrations cascade');
    await asAdmin();
    const info = await scalar('select public.admin_server_info()');
    assert.equal(info.latest_migration_version, null);
    assert.equal(info.latest_migration_name, null);
    assert.equal(num(info.migrations_applied), 0);
    assert.equal(info.console_bundle, 'v2');
  });

  console.log(`${count} isolated admin-console-v2 tests passed; no live rows used.`);
} finally {
  await db.close();
}
