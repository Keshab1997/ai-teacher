import { createClient } from 'npm:@supabase/supabase-js@2';
import { makeTeacherHandler } from './handler.ts';
const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } });
Deno.serve(makeTeacherHandler({
  authenticate: async jwt => {
    const { data, error } = await db.auth.getUser(jwt);
    if (error || !data.user) return null;
    if (!data.user.is_anonymous) {
      // Internal call still verifies the original user JWT. Sync failures may
      // not extend the SQL-enforced 15-minute Play entitlement lease.
      try { await fetch(`${Deno.env.get('SUPABASE_URL')}/functions/v1/verify-purchase`, {
        method:'POST', signal:AbortSignal.timeout(60000),
        headers:{Authorization:`Bearer ${jwt}`,apikey:Deno.env.get('SUPABASE_ANON_KEY')!,'Content-Type':'application/json'},
        body:'{"action":"sync"}',
      }); } catch (_) { /* Existing lease expiry remains authoritative. */ }
    }
    return data.user.id;
  },
  configured: () => !!Deno.env.get('TEACHER_HUB_TOKEN') && !!Deno.env.get('TEACHER_HUB_APP_ID'),
  reserve: async args => {
    const { data, error } = await db.rpc('reserve_teacher_ai', args); if (error) throw error; return data; },
  finish: async (id, user, status, response) => {
    const { error } = await db.from('teacher_ai_requests').update({ status, response }).eq('request_id', id).eq('user_id', user).eq('status', 'reserved');
    if (error) throw error;
  },
  hub: payload => fetch('https://ai-key-hub-pi.vercel.app/functions/v1/ai-chat', {
    method: 'POST', signal: AbortSignal.timeout(70000),
    headers: { 'Content-Type': 'application/json', 'x-app-id': Deno.env.get('TEACHER_HUB_APP_ID')!, 'x-app-token': Deno.env.get('TEACHER_HUB_TOKEN')! },
    body: JSON.stringify(payload),
  }),
}));
