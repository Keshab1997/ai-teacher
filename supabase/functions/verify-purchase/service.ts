import { importPKCS8, SignJWT } from 'npm:jose@5.9.6';
import { verifiedPurchase, plans } from './policy.ts';
export class PurchaseError extends Error {
  constructor(public code: string, public status=503) { super(code); }
}
let cached: { token: string; until: number } | null = null;
async function playAccessToken(): Promise<string> {
  if(cached && cached.until>Date.now()) return cached.token;
  const raw=Deno.env.get('PLAY_SERVICE_ACCOUNT_JSON');
  if(!raw) throw new PurchaseError('server_not_configured');
  const account=JSON.parse(raw);
  const audience='https://oauth2.googleapis.com/token';
  const key=await importPKCS8(account.private_key,'RS256');
  const assertion=await new SignJWT({scope:'https://www.googleapis.com/auth/androidpublisher'})
    .setProtectedHeader({alg:'RS256',typ:'JWT'}).setIssuer(account.client_email)
    .setAudience(audience).setIssuedAt().setExpirationTime('1h').sign(key);
  const response=await fetch(audience,{method:'POST',signal:AbortSignal.timeout(15000),headers:{'Content-Type':'application/x-www-form-urlencoded'},body:new URLSearchParams({grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion})});
  if(!response.ok) throw new PurchaseError('play_auth_unavailable');
  const data=await response.json(); if(typeof data.access_token!=='string') throw new PurchaseError('play_auth_unavailable');
  cached={token:data.access_token,until:Date.now()+3000000}; return cached.token;
}
export async function verifyAndApply(db: any, user: string, token: string, product: string) {
  if(!plans.includes(product) || !token || token.length>8192) throw new PurchaseError('invalid_purchase',400);
  const packageName=Deno.env.get('PLAY_PACKAGE_NAME');
  // Never let a client or mis-set package secret grant another app's products.
  if(packageName!=='com.keshabstudios.aiteacher') throw new PurchaseError('server_not_configured');
  const checked=new Date().toISOString();
  const {data:previous,error:lookupError}=await db.from('subscriptions').select('purchase_token').eq('user_id',user).eq('platform','play').maybeSingle();
  if(lookupError) throw new PurchaseError('verification_storage_unavailable');
  const access=await playAccessToken();
  const base=`https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}/purchases`;
  const response=await fetch(`${base}/subscriptionsv2/tokens/${encodeURIComponent(token)}`,{headers:{Authorization:`Bearer ${access}`},signal:AbortSignal.timeout(15000)});
  if(!response.ok) {
    if(response.status===404 || response.status===410) {
      // A known receipt revoked/removed by Play must immediately lose access.
      const {error}=await db.from('subscriptions').update({is_active:false,play_verified_at:checked}).eq('user_id',user).eq('platform','play').eq('purchase_token',token);
      if(error) throw new PurchaseError('verification_storage_unavailable');
      throw new PurchaseError('purchase_not_valid',402);
    }
    throw new PurchaseError('play_verify_unavailable');
  }
  const purchase=await response.json();
  let result;
  try {result=await verifiedPurchase(purchase,user,product,previous?.purchase_token===token);}
  catch {throw new PurchaseError('purchase_mismatch',403);}
  if(result.needs_ack) {
    const ack=await fetch(`${base}/subscriptions/${encodeURIComponent(product)}/tokens/${encodeURIComponent(token)}:acknowledge`,{method:'POST',headers:{Authorization:`Bearer ${access}`,'Content-Type':'application/json'},body:'{}',signal:AbortSignal.timeout(15000)});
    if(!ack.ok) throw new PurchaseError('acknowledgement_pending');
  }
  const {error}=await db.rpc('apply_verified_play',{p_user:user,p_token:token,p_product:product,p_active:result.active,p_expiry:result.expires_at,p_checked:checked});
  if(error) throw new PurchaseError(error.code==='42501'?'purchase_account_conflict':'verification_storage_unavailable',error.code==='42501'?403:503);
  return {active:result.active,expires_at:result.expires_at,product_id:product};
}
// Invoked on demand, including before paid AI requests. No scheduler secret or
// public webhook is needed; unverified leases expire even if no client returns.
export async function refreshPlayEntitlement(db: any,user: string) {
  const {data:row,error}=await db.from('subscriptions').select('platform,purchase_token,plan_id,play_verified_at').eq('user_id',user).maybeSingle();
  if(error) throw new PurchaseError('verification_storage_unavailable');
  if(!row || row.platform!=='play') return;
  if(row.play_verified_at && Date.parse(row.play_verified_at)>Date.now()-5*60000) return;
  if(row.purchase_token) await verifyAndApply(db,user,row.purchase_token,row.plan_id);
}
