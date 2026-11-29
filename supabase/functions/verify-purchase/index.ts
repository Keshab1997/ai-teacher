import { createClient } from 'npm:@supabase/supabase-js@2';
import { verifyAndApply, refreshPlayEntitlement, PurchaseError } from './service.ts';
const cors={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info','Access-Control-Allow-Methods':'POST,OPTIONS','Content-Type':'application/json','Cache-Control':'no-store'};
const json=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:cors});
const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false,autoRefreshToken:false}});
Deno.serve(async(req:Request)=>{
  if(req.method==='OPTIONS') return new Response('ok',{headers:cors});
  if(req.method!=='POST') return json({error:'method_not_allowed'},405);
  const jwt=req.headers.get('Authorization')?.match(/^Bearer (.+)$/i)?.[1];
  if(!jwt) return json({error:'invalid_token'},401);
  try {
    const {data,error}=await db.auth.getUser(jwt);
    if(error || !data.user) return json({error:'invalid_token'},401);
    // Receipts are tied to a recoverable, signed-in app account.
    if(data.user.is_anonymous) return json({error:'sign_in_required'},403);
    const text=await req.text();
    if(text.length>12000) return json({error:'invalid_request'},400);
    let input;try{input=JSON.parse(text);}catch{return json({error:'invalid_request'},400);}
    if(input.action==='sync') {
      await refreshPlayEntitlement(db,data.user.id);
      return json({synced:true});
    }
    if(typeof input.purchase_token!=='string'||typeof input.product_id!=='string')return json({error:'invalid_request'},400);
    return json(await verifyAndApply(db,data.user.id,input.purchase_token,input.product_id));
  } catch(error) {
    // Do not log raw provider errors, receipts or service-account information.
    return json({error:error instanceof PurchaseError?error.code:'verification_unavailable'},error instanceof PurchaseError?error.status:503);
  }
});
