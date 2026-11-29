import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE??'@electric-sql/pglite');
const db=new PGlite();
const a='10000000-0000-4000-8000-000000000001',b='10000000-0000-4000-8000-000000000002';
const tables=['profiles','subscriptions','study_pages','ai_usage','student_attendance','homework_tasks','study_memories','teacher_ai_requests','play_purchase_claims'];
let count=0;const test=async(name,fn)=>{await fn();console.log(`PASS ${name}`);count++;};
try{
 await db.exec(`create role anon;create role authenticated;create role service_role;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;grant usage on schema auth to authenticated,anon;grant execute on function auth.uid() to authenticated,anon;insert into auth.users values('${a}'),('${b}');`);
 for(const t of tables)await db.exec(`create table public.${t}(user_id uuid primary key references auth.users(id) on delete cascade);insert into public.${t} values('${a}'),('${b}');`);
 await db.exec(`create table public.promo_codes(id int primary key,created_by uuid references auth.users(id) on delete set null);insert into promo_codes values(1,'${a}');`);
 const migration=await readFile(new URL('../supabase/migrations/0019_account_deletion_boundary.sql',import.meta.url),'utf8');await db.exec(migration);await db.exec(migration);
 await test('anonymous role cannot invoke account deletion',async()=>{await db.exec('set role anon');await assert.rejects(()=>db.exec('select public.delete_own_account()'),e=>e.code==='42501');await db.exec('reset role');});
 await test('missing authenticated identity cannot delete',async()=>{await db.exec('set role authenticated');await assert.rejects(()=>db.exec('select public.delete_own_account()'),e=>e.code==='42501');await db.exec('reset role');});
 await test('no caller-supplied target is accepted',async()=>{await db.exec(`set request.jwt.claim.sub='${a}';set role authenticated;`);await assert.rejects(()=>db.exec(`select public.delete_own_account('${b}')`),e=>e.code==='42883');await db.exec('reset role');});
 await test('authenticated caller deletes only itself and dependent fixture rows',async()=>{
  await db.exec('set role authenticated;select public.delete_own_account();reset role;');
  assert.deepEqual((await db.query('select id from auth.users')).rows,[{id:b}]);
  for(const t of tables)assert.deepEqual((await db.query(`select user_id from public.${t}`)).rows,[{user_id:b}]);
 });
 await test('non-owner promo actor is anonymized, not another account deleted',async()=>{assert.equal((await db.query('select created_by from promo_codes')).rows[0].created_by,null);});
 await test('repeat self-delete cannot affect remaining user',async()=>{await db.exec('set role authenticated;select public.delete_own_account();reset role;');assert.equal((await db.query('select count(*)::int as n from auth.users')).rows[0].n,1);});
 console.log(`${count} isolated deletion boundary tests passed (live FK cascades are verified separately by metadata).`);
}finally{await db.close();}
