import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { accountBinding, verifiedPurchase } from '../functions/verify-purchase/policy.ts';
if(!globalThis.crypto)Object.defineProperty(globalThis,'crypto',{value:webcrypto});
async function main(){
 const user='user-a',product='ai_teacher_premium_monthly';let count=0;
 const purchase:any={subscriptionState:'SUBSCRIPTION_STATE_ACTIVE',acknowledgementState:'ACKNOWLEDGEMENT_STATE_PENDING',externalAccountIdentifiers:{obfuscatedExternalAccountId:await accountBinding(user)},lineItems:[{productId:product,expiryTime:new Date(Date.now()+86400000).toISOString()}]};
 const check=async(name:string,fn:()=>Promise<void>)=>{await fn();count++;console.log(`PASS ${name}`);};
 await check('valid bound receipt is active and needs acknowledgement',async()=>{const r=await verifiedPurchase(purchase,user,product,false);assert.equal(r.active,true);assert.equal(r.needs_ack,true);});
 await check('wrong account cannot claim receipt',async()=>{await assert.rejects(()=>verifiedPurchase(purchase,'other',product,false));});
 await check('wrong/unsupported product rejected',async()=>{await assert.rejects(()=>verifiedPurchase(purchase,user,'forged',false));await assert.rejects(()=>verifiedPurchase(purchase,user,'ai_teacher_premium_yearly',false));});
 await check('multiple line items not ambiguously assigned',async()=>{await assert.rejects(()=>verifiedPurchase({...purchase,lineItems:[...purchase.lineItems,...purchase.lineItems]},user,product,false));});
 await check('legacy unbound receipt requires pre-existing trusted owner',async()=>{const legacy={...purchase,externalAccountIdentifiers:{}};await assert.rejects(()=>verifiedPurchase(legacy,user,product,false));assert.equal((await verifiedPurchase(legacy,user,product,true)).active,true);});
 await check('cancelled subscription retains remaining paid time',async()=>{assert.equal((await verifiedPurchase({...purchase,subscriptionState:'SUBSCRIPTION_STATE_CANCELED'},user,product,false)).active,true);});
 await check('grace period retains access, hold/pause/pending/expired lose access',async()=>{assert.equal((await verifiedPurchase({...purchase,subscriptionState:'SUBSCRIPTION_STATE_IN_GRACE_PERIOD'},user,product,false)).active,true);for(const state of ['SUBSCRIPTION_STATE_ON_HOLD','SUBSCRIPTION_STATE_PAUSED','SUBSCRIPTION_STATE_PENDING','SUBSCRIPTION_STATE_EXPIRED'])assert.equal((await verifiedPurchase({...purchase,subscriptionState:state},user,product,false)).active,false);});
 await check('missing/expired expiry cannot grant premium',async()=>{await assert.rejects(()=>verifiedPurchase({...purchase,lineItems:[{productId:product}]},user,product,false));assert.equal((await verifiedPurchase({...purchase,lineItems:[{productId:product,expiryTime:'2020-01-01T00:00:00Z'}]},user,product,false)).active,false);});
 await check('unknown state fails closed',async()=>{await assert.rejects(()=>verifiedPurchase({...purchase,subscriptionState:'UNKNOWN'},user,product,false));});
 console.log(`${count} Play policy tests passed.`);
}
main().catch(e=>{console.error(e);process.exitCode=1;});
