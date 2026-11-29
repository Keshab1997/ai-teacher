export const plans = ['ai_teacher_premium_monthly','ai_teacher_premium_yearly'];
export async function accountBinding(user: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256',new TextEncoder().encode(`ai-teacher:${user}`));
  return Array.from(new Uint8Array(digest)).map(b=>b.toString(16).padStart(2,'0')).join('');
}
export async function verifiedPurchase(purchase: any, user: string, product: string, previouslyBound: boolean, now=Date.now()) {
  if (!plans.includes(product)) throw new Error('unsupported_product');
  const items = Array.isArray(purchase.lineItems) ? purchase.lineItems : [];
  const matches = items.filter((i: any)=>i.productId===product);
  if (matches.length!==1 || items.length!==1) throw new Error('product_mismatch');
  const expiry = Date.parse(matches[0].expiryTime);
  if (!Number.isFinite(expiry)) throw new Error('invalid_expiry');
  const binding = purchase.externalAccountIdentifiers?.obfuscatedExternalAccountId;
  // Legacy receipts may only be restored by their pre-existing trusted owner.
  if (binding ? binding!==await accountBinding(user) : !previouslyBound) throw new Error('account_mismatch');
  const allowed = ['SUBSCRIPTION_STATE_ACTIVE','SUBSCRIPTION_STATE_IN_GRACE_PERIOD','SUBSCRIPTION_STATE_CANCELED'];
  const active = allowed.includes(purchase.subscriptionState) && expiry>now;
  const states = [...allowed,'SUBSCRIPTION_STATE_EXPIRED','SUBSCRIPTION_STATE_ON_HOLD','SUBSCRIPTION_STATE_PAUSED','SUBSCRIPTION_STATE_PENDING','SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED'];
  if (!states.includes(purchase.subscriptionState)) throw new Error('unknown_state');
  return { active, expires_at: new Date(expiry).toISOString(), product_id: product,
    needs_ack: active && purchase.acknowledgementState==='ACKNOWLEDGEMENT_STATE_PENDING' };
}
