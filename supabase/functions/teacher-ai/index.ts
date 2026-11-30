import { createClient } from 'npm:@supabase/supabase-js@2';
import { makeTeacherHandler } from './handler.ts';

const db = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const PLAY_REVERIFY_WINDOW_MS = 10 * 60 * 1000;

interface EdgeRuntimeLike {
  waitUntil?: (promise: Promise<unknown>) => void;
}

function runWaitUntil(task: Promise<unknown>): Promise<unknown> {
  const safe = task.catch(() => {});
  const rt = (globalThis as unknown as { EdgeRuntime?: EdgeRuntimeLike }).EdgeRuntime;
  if (rt && typeof rt.waitUntil === 'function') {
    try {
      rt.waitUntil(safe);
    } catch {
      /* ignore */
    }
  }
  return task;
}

Deno.serve(makeTeacherHandler({
  authenticate: async jwt => {
    const { data, error } = await db.auth.getUser(jwt);
    if (error || !data.user) return null;
    if (!data.user.is_anonymous) {
      // Only invoke verify-purchase when the user holds an active Play
      // subscription whose 15-minute SQL lease is older than 10 minutes.
      // Free users and freshly verified Pro users skip the extra cold-start hop.
      try {
        const { data: sub } = await db
          .from('subscriptions')
          .select('platform,is_active,expires_at,play_verified_at')
          .eq('user_id', data.user.id)
          .maybeSingle();
        const now = Date.now();
        const notExpired = !sub?.expires_at || Date.parse(String(sub.expires_at)) > now;
        const verifiedAgeMs = sub?.play_verified_at
          ? now - Date.parse(String(sub.play_verified_at))
          : Number.POSITIVE_INFINITY;
        if (
          sub &&
          sub.platform === 'play' &&
          sub.is_active &&
          notExpired &&
          verifiedAgeMs > PLAY_REVERIFY_WINDOW_MS
        ) {
          await fetch(`${Deno.env.get('SUPABASE_URL')}/functions/v1/verify-purchase`, {
            method: 'POST',
            signal: AbortSignal.timeout(15000),
            headers: {
              Authorization: `Bearer ${jwt}`,
              apikey: Deno.env.get('SUPABASE_ANON_KEY')!,
              'Content-Type': 'application/json',
            },
            body: '{"action":"sync"}',
          });
        }
      } catch (_) {
        /* Existing SQL lease expiry remains authoritative. */
      }
    }
    return data.user.id;
  },
  configured: () => !!Deno.env.get('TEACHER_HUB_TOKEN') && !!Deno.env.get('TEACHER_HUB_APP_ID'),
  reserve: async args => {
    const { data, error } = await db.rpc('reserve_teacher_ai', args);
    if (error) throw error;
    return data;
  },
  finish: async (id, user, status, response) => {
    await runWaitUntil(
      (async () => {
        const { error } = await db
          .from('teacher_ai_requests')
          .update({ status, response })
          .eq('request_id', id)
          .eq('user_id', user)
          .eq('status', 'reserved');
        if (error) throw error;
      })(),
    );
  },
  hub: payload => fetch('https://ai-key-hub-pi.vercel.app/functions/v1/ai-chat', {
    method: 'POST',
    signal: AbortSignal.timeout(90000),
    headers: {
      'Content-Type': 'application/json',
      ...(payload.stream === true ? { Accept: 'text/event-stream' } : {}),
      'x-app-id': Deno.env.get('TEACHER_HUB_APP_ID')!,
      'x-app-token': Deno.env.get('TEACHER_HUB_TOKEN')!,
    },
    body: JSON.stringify(payload),
  }),
}));
