import { createClient } from 'npm:@supabase/supabase-js@2';
import { makeTeacherHandler } from './handler.ts';
import {
  cacheKey,
  fetchGoogleNews,
  type GroundResult,
  type GroundSettings,
} from './grounding.ts';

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
  const rt =
    (globalThis as unknown as { EdgeRuntime?: EdgeRuntimeLike }).EdgeRuntime;
  if (rt && typeof rt.waitUntil === 'function') {
    try {
      rt.waitUntil(safe);
    } catch {
      /* ignore */
    }
  }
  return task;
}

// --- app_config: grounding settings, cached 60 seconds ---------------------
// Two students asking back-to-back must not cost two reads, but the Config tab
// promises the owner that a save reaches Deepa "within about a minute": the read
// is one row by primary key, so a minute costs nothing. A failed read falls back
// to "search on, no calendar" and is never cached.
const SETTINGS_TTL_MS = 60 * 1000;
// A failed read keeps the self-contained RSS path: it needs nothing but fetch.
const DEFAULT_SETTINGS: GroundSettings = {
  realtimeSearchEnabled: true,
  boardCalendarBn: '',
  boardCalendarEn: '',
  hubWebSearch: false,
};
let settingsCache: { at: number; value: GroundSettings } | null = null;

async function loadGroundSettings(): Promise<GroundSettings> {
  if (settingsCache && Date.now() - settingsCache.at < SETTINGS_TTL_MS) {
    return settingsCache.value;
  }
  try {
    const { data, error } = await db
      .from('app_config')
      .select(
        'realtime_search_enabled,board_calendar_bn,board_calendar_en,hub_web_search_enabled',
      )
      .eq('id', 1)
      .maybeSingle();
    if (error) return DEFAULT_SETTINGS;
    const value: GroundSettings = {
      realtimeSearchEnabled: data?.realtime_search_enabled !== false,
      boardCalendarBn: String(data?.board_calendar_bn ?? ''),
      boardCalendarEn: String(data?.board_calendar_en ?? ''),
      hubWebSearch: data?.hub_web_search_enabled === true,
    };
    settingsCache = { at: Date.now(), value };
    return value;
  } catch (error) {
    console.error('teacher_ai_settings_load_failed', String(error));
    return DEFAULT_SETTINGS;
  }
}

// --- live news: per-instance limiter, 12-hour cache, 6-second budget --------
// Deepa only searches for time-sensitive doubts, but one busy exam morning can
// still stack up: 20 searches a minute per instance is plenty for a class of
// students, and the cache means the same question is fetched once.
const SEARCH_LIMIT = 20;
const SEARCH_WINDOW_MS = 60 * 1000;
const SEARCH_CACHE_TTL_MS = 12 * 60 * 60 * 1000;
const GROUND_BUDGET_MS = 6000;
let searchStamps: number[] = [];

function allowSearch(): boolean {
  const now = Date.now();
  searchStamps = searchStamps.filter((at) => now - at < SEARCH_WINDOW_MS);
  if (searchStamps.length >= SEARCH_LIMIT) return false;
  searchStamps.push(now);
  return true;
}

async function ground(query: string): Promise<GroundResult | null> {
  const cleaned = String(query ?? '').trim();
  if (!cleaned || !allowSearch()) return null;
  // The budget is a backstop for a slow database or a wedged fetch: the two
  // feeds already time out at 4 s, this caps the whole lookup at ~6 s.
  const work = (async (): Promise<GroundResult | null> => {
    try {
      const key = await cacheKey(cleaned);
      const { data: hit } = await db
        .from('ai_search_cache')
        .select('result,fetched_at')
        .eq('query_hash', key)
        .maybeSingle();
      if (
        hit &&
        Date.parse(String(hit.fetched_at)) > Date.now() - SEARCH_CACHE_TTL_MS
      ) {
        return { ...(hit.result as GroundResult), cached: true };
      }
      const result = await fetchGoogleNews(cleaned, { timeoutMs: 4000 });
      if (!result) {
        console.error('teacher_ai_news_fetch_empty', cleaned);
        return null;
      }
      // Fire and forget — but handed to EdgeRuntime.waitUntil, because the
      // isolate is frozen the moment the response leaves and a bare floating
      // promise is dropped with it (the first live deploy never wrote a row).
      runWaitUntil(
        Promise.resolve(
          db.from('ai_search_cache').upsert(
            {
              query_hash: key,
              engine: 'google_news_rss',
              result: result as unknown as Record<string, unknown>,
              fetched_at: new Date().toISOString(),
            },
            { onConflict: 'query_hash' },
          ),
        ).catch((error) => {
          console.error('teacher_ai_cache_write_failed', String(error));
        }),
      );
      return result;
    } catch {
      return null;
    }
  })();
  try {
    return await Promise.race([
      work,
      new Promise<null>((resolve) =>
        setTimeout(() => resolve(null), GROUND_BUDGET_MS)
      ),
    ]);
  } catch {
    return null;
  }
}

Deno.serve(makeTeacherHandler({
  authenticate: async (jwt) => {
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
        const notExpired = !sub?.expires_at ||
          Date.parse(String(sub.expires_at)) > now;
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
          await fetch(
            `${Deno.env.get('SUPABASE_URL')}/functions/v1/verify-purchase`,
            {
              method: 'POST',
              signal: AbortSignal.timeout(15000),
              headers: {
                Authorization: `Bearer ${jwt}`,
                apikey: Deno.env.get('SUPABASE_ANON_KEY')!,
                'Content-Type': 'application/json',
              },
              body: '{"action":"sync"}',
            },
          );
        }
      } catch (_) {
        /* Existing SQL lease expiry remains authoritative. */
      }
    }
    return data.user.id;
  },
  configured: () =>
    !!Deno.env.get('TEACHER_HUB_TOKEN') && !!Deno.env.get('TEACHER_HUB_APP_ID'),
  reserve: async (args) => {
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
  hub: (payload, timeoutMs = 90000) =>
    fetch('https://ai-key-hub-pi.vercel.app/functions/v1/ai-chat', {
      method: 'POST',
      signal: AbortSignal.timeout(timeoutMs),
      headers: {
        'Content-Type': 'application/json',
        ...(payload.stream === true ? { Accept: 'text/event-stream' } : {}),
        'x-app-id': Deno.env.get('TEACHER_HUB_APP_ID')!,
        'x-app-token': Deno.env.get('TEACHER_HUB_TOKEN')!,
      },
      body: JSON.stringify(payload),
    }),
  settings: loadGroundSettings,
  ground,
}));
