#!/usr/bin/env node
// npm install --prefix /var/tmp/profile-security @electric-sql/pglite@0.6.1
// PGLITE_MODULE=file:///var/tmp/profile-security/node_modules/@electric-sql/pglite/dist/index.js node tool/test_teacher_gate.mjs
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const { PGlite } = await import(process.env.PGLITE_MODULE ?? '@electric-sql/pglite');
const db = new PGlite(); const root = new URL('../', import.meta.url);
const student='10000000-0000-4000-8000-000000000001', admin='10000000-0000-4000-8000-000000000003';
let n=0, passed=0;
const id=()=>`20000000-0000-4000-8000-${String(++n).padStart(12,'0')}`;
async function scalar(sql) { return Object.values((await db.query(sql)).rows[0])[0]; }
async function reserve(user, action='doubt', study=id(), request=id(), hash='a'.repeat(64)) {
  return scalar(`select public.reserve_teacher_ai('${user}','${request}','${study}','${action}','${hash}')`);
}
async function test(name, fn) { await fn(); passed++; console.log(`PASS ${name}`); }
try {
  await db.exec(await readFile(new URL('supabase/tests/profile_role_lockdown_fixture.sql',root),'utf8'));
  await db.exec(await readFile(new URL('supabase/migrations/0016_profile_role_lockdown.sql',root),'utf8'));
  await db.exec(`create table auth.users(id uuid primary key); insert into auth.users select id from public.profiles;
    create table public.app_config(id integer primary key,ai_enabled boolean,maintenance_mode boolean,free_scans_per_day integer,free_doubts_per_day integer);
    insert into public.app_config values(1,true,false,1,2);
    create table public.subscriptions(user_id uuid primary key,is_active boolean,expires_at timestamptz);
    create function public.is_premium(p_user uuid) returns boolean language sql security definer set search_path=public as $$select exists(select 1 from subscriptions where user_id=p_user and is_active and (expires_at is null or expires_at>now()))$$;`);
  await db.exec(await readFile(new URL('supabase/migrations/0017_teacher_ai_gate.sql',root),'utf8'));
  await test('untrusted clients cannot reserve quotas or alter the ledger',async()=>{
    await db.exec(`set request.jwt.claim.sub='${student}';set role authenticated;`);
    await assert.rejects(()=>reserve(admin),e=>e.code==='42501');
    await assert.rejects(()=>db.exec('delete from public.teacher_ai_requests'),e=>e.code==='42501');
    assert.equal((await scalar('select public.teacher_gate_status()')).admin,false);
    await db.exec('reset role;');
  });
  await test('atomic reservations cap simultaneous attempts',async()=>{
    const attempts=await Promise.all([reserve(student),reserve(student),reserve(student),reserve(student)]);
    assert.equal(attempts.filter(r=>r.reserved).length,2);assert.equal(attempts.filter(r=>r.error==='premium_required').length,2);
  });
  await test('inspection plus first explanation share exactly one scan credit',async()=>{
    const study=id();assert.equal((await reserve(student,'inspect',study)).reserved,true);
    assert.equal((await reserve(student,'scan',study)).reserved,true);
    assert.equal((await reserve(student,'scan')).error,'premium_required');
    assert.equal(await scalar(`select sum(units)::int from public.teacher_ai_requests where user_id='${student}' and meter='scan'`),1);
  });
  await test('in-progress replay and changed payload never dispatch another reservation',async()=>{
    const study=id(),req=id();await reserve(admin,'doubt',study,req);
    assert.equal((await reserve(admin,'doubt',study,req)).error,'request_in_progress');
    assert.equal((await reserve(admin,'doubt',study,req,'b'.repeat(64))).error,'request_conflict');
    await db.exec(`update public.teacher_ai_requests set status='succeeded',response='{"text":"cached"}' where request_id='${req}'`);
    assert.equal((await reserve(admin,'doubt',study,req)).cached.text,'cached');
    assert.equal((await reserve(student,'doubt',study,req)).error,'request_conflict');
  });
  await test('verified admin has unlimited quotas even when student limits are zero',async()=>{
    await db.exec('update public.app_config set free_scans_per_day=0,free_doubts_per_day=0');
    for(let i=0;i<8;i++)assert.equal((await reserve(admin,i%2?'scan':'doubt')).reserved,true);
    await db.exec(`set request.jwt.claim.sub='${admin}';set role authenticated;`);
    const status=await scalar('select public.teacher_gate_status()');assert.equal(status.admin,true);assert.equal(status.scan_limit,-1);assert.equal(status.doubt_limit,-1);
    await db.exec('reset role;');
  });
  await test('server premium and expired premium are distinguished',async()=>{
    await db.exec(`insert into public.subscriptions values('${student}',true,now()+interval '1 day')`);
    assert.equal((await reserve(student)).reserved,true);
    await db.exec(`update public.subscriptions set expires_at=now()-interval '1 day'`);
    assert.equal((await reserve(student)).error,'premium_required');
  });
  await test('admin is not exempt from kill switch or maintenance',async()=>{
    await db.exec('update public.app_config set ai_enabled=false');assert.equal((await reserve(admin)).error,'ai_paused');
    await db.exec('update public.app_config set ai_enabled=true,maintenance_mode=true');assert.equal((await reserve(admin)).error,'ai_paused');
    await db.exec('update public.app_config set maintenance_mode=false');
  });
  await test('client-reported usage is not the authority; ledger stays server owned',async()=>{
    assert.equal(await scalar("select has_table_privilege('authenticated','public.teacher_ai_requests','INSERT')"),false);
    assert.equal(await scalar("select relrowsecurity from pg_class where oid='public.teacher_ai_requests'::regclass"),true);
  });
  console.log(`${passed} isolated teacher-gate database tests passed.`);
} finally { await db.close(); }
