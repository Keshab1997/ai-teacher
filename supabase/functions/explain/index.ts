// Retired legacy endpoint. Never restore provider calls here: every supported
// AI operation must use the JWT-verified teacher-ai quota/entitlement gate.
// Keep a tombstone so an ordinary redeploy cannot reopen the old spend path.
const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization,apikey,content-type,x-client-info',
  'Access-Control-Allow-Methods': 'POST,OPTIONS',
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
};
Deno.serve((req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers });
  return new Response(JSON.stringify({
    error: 'legacy_endpoint_retired',
    message: 'Update the app. AI requests must use teacher-ai.',
  }), { status: 410, headers });
});
