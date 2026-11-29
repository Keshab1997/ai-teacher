#!/usr/bin/env node
// Isolated PostgreSQL-engine tests, never a connection to a Supabase project.
// npm install --prefix /var/tmp/profile-security @electric-sql/pglite@0.6.1
// PGLITE_MODULE=file:///var/tmp/profile-security/node_modules/@electric-sql/pglite/dist/index.js node tool/test_profile_security.mjs
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const { PGlite } = await import(process.env.PGLITE_MODULE ?? '@electric-sql/pglite');
const db = new PGlite();
const root = new URL('../', import.meta.url);
const a = '10000000-0000-4000-8000-000000000001';
const b = '10000000-0000-4000-8000-000000000002';
const admin = '10000000-0000-4000-8000-000000000003';
const fresh = '10000000-0000-4000-8000-000000000004';
let count = 0;
async function test(name, fn) { await fn(); count++; console.log(`PASS ${name}`); }
async function scalar(sql) { const result = await db.query(sql); return Object.values(result.rows[0])[0]; }
async function actor(role, id = a) {
  await db.exec(`reset role; set request.jwt.claim.sub = '${id}'; set role ${role};`);
}
async function denied(sql) {
  await assert.rejects(() => db.exec(sql), error => error.code === '42501');
}
try {
  await db.exec(await readFile(new URL('supabase/tests/profile_role_lockdown_fixture.sql', root), 'utf8'));
  assert.equal(await scalar("select has_column_privilege('authenticated','public.profiles','role','UPDATE')"), true);
  const migration = await readFile(new URL('supabase/migrations/0016_profile_role_lockdown.sql', root), 'utf8');
  await db.exec(migration);
  await db.exec(migration); // Reapplication must not broaden access or duplicate triggers.
  await test('role/timestamp/delete/anon grants removed, approved fields retained', async () => {
    for (const column of ['role', 'created_at']) {
      for (const op of ['INSERT','UPDATE']) assert.equal(await scalar(`select has_column_privilege('authenticated','public.profiles','${column}','${op}')`), false);
    }
    assert.equal(await scalar("select has_table_privilege('authenticated','public.profiles','DELETE')"), false);
    assert.equal(await scalar("select has_table_privilege('anon','public.profiles','SELECT')"), false);
    for (const column of ['id','display_name','class_level','language','board','subjects']) {
      for (const op of ['INSERT','UPDATE']) assert.equal(await scalar(`select has_column_privilege('authenticated','public.profiles','${column}','${op}')`), true);
    }
  });
  await actor('authenticated');
  await test('student can edit only own learning fields', async () => {
    await db.exec(`update public.profiles set display_name='Riya',class_level='8',board='WBBSE',subjects=array['Science'],language='en' where id='${a}';`);
    assert.equal(await scalar(`select display_name from public.profiles where id='${a}'`), 'Riya');
    assert.equal(await scalar(`select count(*) from public.profiles where id='${b}'`), 0);
    await db.exec(`update public.profiles set display_name='not allowed' where id='${b}'`);
  });
  await test('existing profile upsert preserves compatibility', async () => {
    await db.exec(`insert into public.profiles(id,display_name,class_level,board,subjects) values ('${a}','Riya updated','9','WBBSE',array['Maths']) on conflict(id) do update set id=excluded.id,display_name=excluded.display_name,class_level=excluded.class_level,board=excluded.board,subjects=excluded.subjects;`);
    assert.equal(await scalar(`select class_level from public.profiles where id='${a}'`), '9');
  });
  await test('direct role promotion and forged creation time rejected', async () => {
    await denied(`update public.profiles set role='admin' where id='${a}'`);
    await denied(`update public.profiles set created_at='2000-01-01' where id='${a}'`);
    assert.equal(await scalar('select public.is_admin()'), false);
    await denied('select public.test_admin_gate()');
  });
  await test('delete/reinsert and foreign-owner insert rejected', async () => {
    await denied(`delete from public.profiles where id='${a}'`);
    await denied(`insert into public.profiles(id,display_name) values ('${fresh}','Foreign row')`);
    await denied(`insert into public.profiles(id,role) values ('${a}','admin') on conflict(id) do update set role=excluded.role`);
  });
  await test('new own profile inserts with default student role', async () => {
    await actor('authenticated', fresh);
    await db.exec(`insert into public.profiles(id,display_name,class_level,board,subjects) values ('${fresh}','New student','7','CBSE',array['Science'])`);
    assert.equal(await scalar('select public.is_admin()'), false);
    await denied(`update public.profiles set id='20000000-0000-4000-8000-000000000001' where id='${fresh}'`);
  });
  await test('anon has no profile write access', async () => {
    await actor('anon');
    await denied(`insert into public.profiles(id,display_name) values ('${a}','Anonymous')`);
    await denied(`update public.profiles set display_name='Anonymous' where id='${a}'`);
  });
  await test('client-side admin status does not permit role-management writes', async () => {
    await actor('authenticated', admin);
    assert.equal(await scalar('select public.test_admin_gate()'), true);
    await denied(`update public.profiles set role='student' where id='${admin}'`);
  });
  await test('defence-in-depth trigger rejects sensitive changes if grants regress', async () => {
    await db.exec('reset role; grant update(role,created_at),insert(role,created_at) on public.profiles to authenticated;');
    await actor('authenticated');
    await denied(`update public.profiles set role='admin' where id='${a}'`);
    await denied(`update public.profiles set created_at='2000-01-01' where id='${a}'`);
    await denied(`insert into public.profiles(id,role) values ('${a}','admin') on conflict(id) do update set role=excluded.role`);
    await db.exec('reset role;'); await db.exec(migration);
  });
  await test('trusted service-role provisioning remains available', async () => {
    await actor('service_role');
    await db.exec(`update public.profiles set role='admin' where id='${fresh}'`);
    assert.equal(await scalar(`select public.is_admin('${fresh}')`), true);
    await db.exec(`update public.profiles set role='student' where id='${fresh}'`);
    assert.equal(await scalar(`select display_name from public.profiles where id='${b}'`), 'Student B');
  });
  console.log(`${count} isolated PostgreSQL security tests passed; no live student rows used.`);
} finally { await db.close(); }
