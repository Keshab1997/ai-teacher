// Run: npx --prefix /var/tmp/teacher-gate-tests tsx supabase/tests/teacher_gate_handler_test.ts
import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { makeTeacherHandler, type TeacherGateDeps } from '../functions/teacher-ai/handler.ts';
if (!globalThis.crypto) Object.defineProperty(globalThis,'crypto',{value:webcrypto});
async function main() {
  let calls=0,reservations=0,finished=0,enabled=true,valid=true;
  let decision:Record<string,unknown>={reserved:true};
  const deps:TeacherGateDeps={authenticate:async()=>valid?'verified-user':null,configured:()=>enabled,reserve:async args=>{reservations++;assert.equal(args.p_user,'verified-user');return decision;},finish:async()=>{finished++;},hub:async payload=>{calls++;assert.equal(payload.max_tokens,payload.eco===true?768:2048);assert.equal(payload.feature,'ai_teacher_text');return Response.json({text:'Safe answer',usage:{total_tokens:20},secret:'must-not-forward'});}};
  const handle=makeTeacherHandler(deps);
  const input={request_id:'20000000-0000-4000-8000-000000000001',study_id:'20000000-0000-4000-8000-000000000002',action:'doubt',messages:[{role:'user',content:'Explain plants'}],user_id:'forged-admin',max_tokens:999999};
  const req=(value:unknown=input,auth=true)=>new Request('https://test/teacher-ai',{method:'POST',headers:auth?{Authorization:'Bearer verified-jwt'}:{},body:JSON.stringify(value)});
  assert.equal((await handle(req(input,false))).status,401);valid=false;assert.equal((await handle(req())).status,401);valid=true;
  enabled=false;assert.equal((await handle(req())).status,503);enabled=true;assert.equal(reservations,0);
  assert.equal((await handle(req({...input,action:'admin-unlimited'}))).status,400);
  assert.equal((await handle(req({...input,messages:[{role:'user',content:[{type:'image_url',image_url:{url:'https://private.example/image'}}]}]}))).status,400);
  decision={error:'premium_required'};assert.equal((await handle(req())).status,402);assert.equal(calls,0);
  decision={error:'ai_paused'};assert.equal((await handle(req())).status,503);assert.equal(calls,0);
  decision={cached:{text:'Cached'}};assert.equal((await(await handle(req())).json()).text,'Cached');assert.equal(calls,0);
  decision={reserved:true};const answer=await(await handle(req())).json();assert.equal(answer.text,'Safe answer');assert.equal(answer.secret,undefined);assert.equal(calls,1);assert.equal(finished,1);

  // Eco + SSE streaming pass-through sanitizes chunks and settles reservation
  deps.hub=async payload=>{
    calls++;
    assert.equal(payload.stream,true);
    assert.equal(payload.eco,true);
    assert.equal(payload.max_tokens,768);
    const enc=new TextEncoder();
    const sse=new ReadableStream<Uint8Array>({
      start(c){
        c.enqueue(enc.encode('event: meta\ndata: {"provider":"google","model":"gemini-2.5-flash","key_name":"secret-key"}\n\n'));
        c.enqueue(enc.encode('event: delta\ndata: {"text":"Hello "}\n\n'));
        c.enqueue(enc.encode('event: delta\ndata: {"text":"student!"}\n\n'));
        c.enqueue(enc.encode('event: done\ndata: {"text":"Hello student!","provider":"google","model":"gemini-2.5-flash","usage":{"total_tokens":12},"secret":"hidden"}\n\n'));
        c.close();
      }
    });
    return new Response(sse,{status:200,headers:{'Content-Type':'text/event-stream'}});
  };
  const sseRes=await handle(req({...input,stream:true,eco:true}));
  assert.equal(sseRes.status,200);
  assert.match(sseRes.headers.get('content-type')??'',/text\/event-stream/);
  const sseText=await sseRes.text();
  assert.match(sseText,/event: delta/);
  assert.match(sseText,/Hello student!/);
  assert.equal(sseText.includes('secret-key'),false);
  assert.equal(sseText.includes('hidden'),false);
  assert.equal(finished,2);

  deps.reserve=async()=>{throw new Error('database offline')};assert.equal((await handle(req())).status,503);assert.equal(calls,2);
  deps.reserve=async()=>({reserved:true});deps.hub=async()=>new Response('secret error',{status:500});assert.equal((await handle(req())).status,502);assert.equal(finished,3);
  console.log('PASS handler: JWT/config/payload validation, server-derived user, quota/kill switch, cached replay, SSE streaming + Eco mode, bounded upstream options, sanitized errors, fail-closed database failure (12 scenarios).');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
