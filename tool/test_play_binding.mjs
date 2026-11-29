import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE??'@electric-sql/pglite');
const db=new PGlite(); const root=new URL('../',import.meta.url);
const user='10000000-0000-4000-8000-000000000001',other='10000000-0000-4000-8000-000000000002';
let count=0;
const scalar=async sql=>Object.values((await db.query(sql)).rows[0])[0];
const apply=(u,token,active=true,checked='now()',expiry="now()+interval '1 day'")=>db.exec(`select public.apply_verified_play('${u}','${token}','ai_teacher_premium_monthly',${active},${expiry},${checked})`);
async function test(name,fn){await fn();count++;console.log(`PASS ${name}`);}
try{
 await db.exec(`create role anon;create role authenticated;create role service_role;create schema auth;create schema extensions;create table auth.users(id uuid primary key);insert into auth.users values('${user}'),('${other}');create table public.subscriptions(user_id uuid primary key references auth.users(id),plan_id text not null,platform text not null default 'play',purchase_token text,is_active boolean not null default true,expires_at timestamptz,updated_at timestamptz default now());`);
 await db.exec(await readFile(new URL('supabase/migrations/0018_play_purchase_binding.sql',root),'utf8'));
 await test('client cannot write claims or invoke trusted grant',async()=>{
  await db.exec('set role authenticated');await assert.rejects(()=>apply(user,'token'),e=>e.code==='42501');await assert.rejects(()=>db.exec('delete from play_purchase_claims'),e=>e.code==='42501');await db.exec('reset role');
 });
 await test('verified receipt grants finite lease; same-owner replay works',async()=>{await apply(user,'token');assert.equal(await scalar(`select is_premium('${user}')`),true);await apply(user,'token');assert.equal(await scalar('select count(*)::int from play_purchase_claims'),1);});
 await test('same receipt never binds to another account',async()=>{await assert.rejects(()=>apply(other,'token'),e=>e.code==='42501');assert.equal(await scalar(`select is_premium('${other}')`),false);});
 await test('previous receipts remain bound after new receipt replaces current',async()=>{await apply(user,'new-token');await assert.rejects(()=>apply(other,'token'),e=>e.code==='42501');});
 await test('stale response cannot overwrite newer state',async()=>{await assert.rejects(()=>apply(user,'new-token',true,"now()-interval '1 hour'"));});
 await test('inactive or expired receipt loses premium',async()=>{await apply(user,'new-token',false);assert.equal(await scalar(`select is_premium('${user}')`),false);await apply(user,'new-token',true,'now()',"now()-interval '1 day'");assert.equal(await scalar(`select is_premium('${user}')`),false);});
 await test('unrefreshed Play lease expires without needing a client or scheduler',async()=>{await apply(user,'new-token');await db.exec(`update subscriptions set play_verified_at=now()-interval '16 minutes'`);assert.equal(await scalar(`select is_premium('${user}')`),false);});
 await test('manual trusted grants retain previous semantics',async()=>{await db.exec(`update subscriptions set platform='manual',expires_at=null,is_active=true`);assert.equal(await scalar(`select is_premium('${user}')`),true);});
 console.log(`${count} isolated Play binding tests passed.`);
}finally{await db.close();}
