// Run: npx --prefix /var/tmp/teacher-gate-tests tsx supabase/tests/teacher_gate_handler_test.ts
import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { makeTeacherHandler, type TeacherGateDeps } from '../functions/teacher-ai/handler.ts';
if (!globalThis.crypto) Object.defineProperty(globalThis,'crypto',{value:webcrypto});
async function main() {
  let calls=0,reservations=0,finished=0,enabled=true,valid=true;
  let decision:Record<string,unknown>={reserved:true};
  const seenStudies:string[]=[];
  const deps:TeacherGateDeps={
    authenticate:async()=>valid?'verified-user':null,
    configured:()=>enabled,
    reserve:async args=>{reservations++;assert.equal(args.p_user,'verified-user');seenStudies.push(String(args.p_study));return decision;},
    finish:async()=>{finished++;},
    hub:async payload=>{calls++;assert.equal(payload.max_tokens,payload.eco===true?1200:4096);assert.equal(payload.feature,'ai_teacher_text');return Response.json({text:'Safe answer',usage:{total_tokens:20},secret:'must-not-forward'});},
  };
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
  // Doubt turns scope p_study to request_id so multi-turn chats never collide on unique(user_id, study_id, action)
  assert.equal(seenStudies.at(-1),'20000000-0000-4000-8000-000000000001');

  // Eco + SSE streaming pass-through handles TCP-fragmented multi-byte Bangla chunks + non-output events without deadlocking
  deps.hub=async payload=>{
    calls++;
    assert.equal(payload.stream,true);
    assert.equal(payload.eco,true);
    assert.equal(payload.max_tokens,1200);
    const enc=new TextEncoder();
    const rawFrames =
      'event: meta\ndata: {"provider":"google","model":"gemini-3-flash-preview","key_name":"secret-key"}\n\n' +
      ': keepalive\n\n' +
      'event: sources\ndata: {"sources":[]}\n\n' +
      'event: delta\ndata: {"text":"নমস্কার! আমি দীপা সরকার। "}\n\n' +
      'event: delta\ndata: {"text":"ওহমের সূত্র হলো V = IR।"}\n\n' +
      'event: done\ndata: {"text":"নমস্কার! আমি দীপা সরকার। ওহমের সূত্র হলো V = IR।","provider":"google","model":"gemini-3-flash-preview","usage":{"total_tokens":42},"secret":"hidden"}';
    const allBytes = enc.encode(rawFrames);
    // Chop into tiny 19-byte TCP fragments (splitting UTF-8 codepoints and SSE blocks!)
    const sse=new ReadableStream<Uint8Array>({
      start(c){
        for (let i = 0; i < allBytes.length; i += 19) {
          c.enqueue(allBytes.slice(i, i + 19));
        }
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
  assert.match(sseText,/ওহমের সূত্র হলো V = IR।/);
  assert.match(sseText,/event: done/);
  assert.equal(sseText.includes('secret-key'),false);
  assert.equal(sseText.includes('hidden'),false);
  assert.equal(finished,2);

  deps.reserve=async()=>{throw new Error('database offline')};assert.equal((await handle(req())).status,503);assert.equal(calls,2);
  deps.reserve=async()=>({reserved:true});deps.hub=async()=>new Response('secret error',{status:500});assert.equal((await handle(req())).status,502);assert.equal(finished,3);
  console.log('PASS handler: JWT/config/payload validation, server-derived user, quota/kill switch, cached replay, fragmented Bangla SSE streaming + Eco mode, bounded upstream options, sanitized errors, fail-closed database failure (13 scenarios).');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
