import {
  buildSearchQuery,
  formatToday,
  type GroundResult,
  type GroundSettings,
  isTimeSensitive,
  mergeIntoSystem,
  OFFICIAL_BOARD_SITES,
  renderCalendar,
  renderContext,
  sourceRule,
  stripInventedCitations,
} from './grounding.ts';

type Json = Record<string, unknown>;
export interface TeacherGateDeps {
  authenticate: (jwt: string) => Promise<string | null>;
  reserve: (args: Json) => Promise<Json>;
  finish: (
    id: string,
    user: string,
    status: string,
    response: Json | null,
  ) => Promise<void>;
  /** The Hub call; `timeoutMs` caps a live-search attempt (default 90 s). */
  hub: (payload: Json, timeoutMs?: number) => Promise<Response>;
  configured: () => boolean;
  /** app_config: the search switch and the owner's board calendar. */
  settings?: () => Promise<GroundSettings>;
  /** Live news lookup for one query — index.ts owns the cache and the limiter. */
  ground?: (query: string) => Promise<GroundResult | null>;
}
/** Stamp on every response (tool/bundle_teacher_ai.py fills it in): proves which build served a request. */
export const TEACHER_AI_BUILD = '__TEACHER_AI_BUILD__';
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization,apikey,content-type,x-client-info,accept',
  'Access-Control-Allow-Methods': 'POST,OPTIONS',
};
const reply = (data: Json, status = 200, extra: Record<string, string> = {}) =>
  new Response(JSON.stringify(data), {
    status,
    headers: {
      ...cors,
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
      'x-teacher-ai-build': TEACHER_AI_BUILD,
      ...extra,
    },
  });
const sseHeaders = {
  ...cors,
  'x-teacher-ai-build': TEACHER_AI_BUILD,
  'Content-Type': 'text/event-stream; charset=utf-8',
  'Cache-Control': 'no-cache, no-store, no-transform',
  Connection: 'keep-alive',
  'X-Accel-Buffering': 'no',
};
const encodeSse = (event: string, data: Json): Uint8Array =>
  new TextEncoder().encode(
    `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`,
  );
/** A live lookup that has not answered by now is abandoned for a plain answer. */
const WEB_SEARCH_TIMEOUT_MS = 45_000;
const uuid = (v: unknown) =>
  typeof v === 'string' &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
    .test(v);

async function body(req: Request): Promise<Json> {
  const reader = req.body?.getReader();
  if (!reader) throw new Error('body');
  let size = 0;
  const chunks: Uint8Array[] = [];
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > 6 * 1024 * 1024) throw new Error('size');
      chunks.push(value);
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
  const buffer = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    buffer.set(chunk, offset);
    offset += chunk.length;
  }
  return JSON.parse(new TextDecoder().decode(buffer));
}

function messages(value: unknown): { value: unknown[]; image: boolean } {
  if (!Array.isArray(value) || value.length < 1 || value.length > 80) {
    throw new Error('messages');
  }
  let text = 0,
    images = 0;
  for (const m of value) {
    if (!m || !['system', 'user', 'assistant'].includes(m.role)) {
      throw new Error('role');
    }
    if (typeof m.content === 'string') text += m.content.length;
    else if (Array.isArray(m.content) && m.content.length <= 4) {
      for (const p of m.content) {
        if (p?.type === 'text' && typeof p.text === 'string') {
          text += p.text.length;
        } else if (
          p?.type === 'image_url' &&
          typeof p.image_url?.url === 'string' &&
          /^data:image\/(jpeg|png);base64,[a-zA-Z0-9+/=]+$/.test(
            p.image_url.url,
          )
        ) {
          images++;
        } else throw new Error('part');
      }
    } else throw new Error('content');
  }
  if (text > 120000 || images > 1) throw new Error('budget');
  return { value, image: images === 1 };
}

/** The text of the last user turn: plain content, or its text parts joined. */
function lastUserText(value: unknown): string {
  const list = Array.isArray(value) ? value : [];
  for (let index = list.length - 1; index >= 0; index--) {
    const message = list[index] as Json | undefined;
    if (!message || message.role !== 'user') continue;
    if (typeof message.content === 'string') return message.content;
    if (Array.isArray(message.content)) {
      return message.content
        .map((part) =>
          part && (part as Json).type === 'text'
            ? String((part as Json).text ?? '')
            : ''
        )
        .filter((text) => text !== '')
        .join(' ');
    }
    return '';
  }
  return '';
}

/**
 * The Hub's live-search links (Gemini Google Search grounding), for clients
 * that want to show them. Only well-formed {title, url} http(s) pairs, at most
 * ten — the same filter feeds the `sources` count, so the two never disagree.
 */
function sourceLinks(data: Json): { title: string; url: string }[] {
  if (!Array.isArray(data.sources)) return [];
  return data.sources
    .map((item) =>
      item && typeof item === 'object'
        ? {
          title: String((item as Json).title ?? '').slice(0, 200),
          url: String((item as Json).url ?? '').slice(0, 500),
        }
        : null
    )
    .filter(
      (item): item is { title: string; url: string } =>
        item !== null && /^https?:\/\//.test(item.url),
    )
    .slice(0, 10);
}

/**
 * `given`: the links the model was handed to cite (defaults to the Hub's own
 * search links). `extraAllowed`: URLs that merely appeared in the conversation,
 * which the model may repeat without them counting as sources.
 */
function sanitizeAnswer(
  data: Json,
  fallbackText = '',
  given: string[] | null = null,
  extraAllowed: string[] = [],
): Json {
  const raw = typeof data.text === 'string' && data.text.length > 0
    ? data.text
    : fallbackText;
  const links = sourceLinks(data);
  const cited = given ?? links.map((link) => link.url);
  const text = stripInventedCitations(
    raw,
    [...cited, ...OFFICIAL_BOARD_SITES, ...extraAllowed],
    cited.length > 0,
  );
  const out: Json = {
    text,
    provider: String(data.provider ?? 'hub'),
    model: String(data.model ?? ''),
    usage: typeof data.usage === 'object' && data.usage !== null
      ? data.usage
      : {},
  };
  if (typeof data.cached === 'boolean') out.cached = data.cached;
  if (typeof data.hedged === 'boolean') out.hedged = data.hedged;
  if (typeof data.saved_tokens === 'number') {
    out.saved_tokens = data.saved_tokens;
  }
  if (typeof data.latency_ms === 'number') out.latency_ms = data.latency_ms;
  if (typeof data.attempts === 'number') out.attempts = data.attempts;
  if (links.length > 0) out.source_links = links;
  // Grounding flags survive a re-sanitize (streamed answers are sanitized twice).
  if (data.grounded === true) out.grounded = true;
  if (typeof data.sources === 'number') out.sources = data.sources;
  return out;
}

/** A finished answer as a three-event stream: meta, one delta, done. */
function instantSse(
  safe: Json,
  headers: Record<string, string>,
  meta: Json,
): Response {
  const text = String(safe.text ?? '');
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(encodeSse('meta', meta));
      if (text.length > 0) {
        controller.enqueue(encodeSse('delta', { text }));
      }
      controller.enqueue(encodeSse('done', safe));
      controller.close();
    },
  });
  return new Response(stream, {
    status: 200,
    headers: { ...sseHeaders, ...headers },
  });
}

function instantCachedSse(
  cached: Json,
  extra: Record<string, string> = {},
): Response {
  const safe = sanitizeAnswer(cached);
  return instantSse(
    { ...safe, cached: true },
    extra,
    { provider: safe.provider, model: safe.model, cached: true, attempts: 0 },
  );
}

export function makeTeacherHandler(deps: TeacherGateDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') {
      return new Response('ok', {
        headers: { ...cors, 'x-teacher-ai-build': TEACHER_AI_BUILD },
      });
    }
    if (req.method !== 'POST') {
      return reply({ error: 'method_not_allowed' }, 405);
    }
    const jwt = req.headers.get('Authorization')?.match(/^Bearer (.+)$/i)?.[1];
    if (!jwt) return reply({ error: 'invalid_token' }, 401);
    let user: string | null;
    try {
      user = await deps.authenticate(jwt);
    } catch {
      return reply({ error: 'auth_unavailable' }, 503);
    }
    if (!user) return reply({ error: 'invalid_token' }, 401);
    if (!deps.configured()) {
      return reply({ error: 'server_not_configured' }, 503);
    }

    let input: Json, payload: Json;
    let wantStream = false;
    try {
      input = await body(req);
      if (
        !uuid(input.request_id) ||
        !uuid(input.study_id) ||
        !['inspect', 'scan', 'doubt'].includes(String(input.action))
      ) {
        throw new Error('request');
      }
      const selected = messages(input.messages);
      wantStream = input.stream === true;
      const eco = input.eco === true;
      const compactHistory = input.compact_history === true;
      const hedged = input.hedged === true;
      const tier = input.tier === 'fast' || input.tier === 'smart'
        ? String(input.tier)
        : undefined;
      // Model/tools/token budgets are server policy, never arbitrary client options.
      // Give ample room (4096 normal / 1200 eco) because Gemini 2.5/3 counts
      // internal thinking tokens + multi-token Indic scripts inside max_tokens.
      payload = {
        messages: selected.value,
        feature: selected.image ? 'ai_teacher_page' : 'ai_teacher_text',
        temperature: 0.4,
        max_tokens: eco ? 1200 : 4096,
        cache: true,
        ...(wantStream ? { stream: true } : {}),
        ...(eco ? { eco: true } : {}),
        ...(compactHistory ? { compact_history: true } : {}),
        ...(hedged ? { hedged: true } : {}),
        ...(tier ? { tier } : {}),
      };
    } catch {
      return reply({ error: 'invalid_request' }, 400);
    }

    const hashPayload = { ...payload };
    delete hashPayload.stream;
    const digest = await crypto.subtle.digest(
      'SHA-256',
      new TextEncoder().encode(JSON.stringify(hashPayload)),
    );
    const hash = Array.from(new Uint8Array(digest))
      .map((b) => b.toString(16).padStart(2, '0'))
      .join('');

    // Scope non-inspect turns to their unique `request_id` so multi-turn Chat
    // Studio sessions and retries after a stopped scan never collide on
    // `unique(user_id, study_id, action)`, while exact replays still hit `request_id`.
    const effectiveStudyId = input.action === 'inspect'
      ? input.study_id
      : input.request_id;

    let reservation: Json;
    try {
      reservation = await deps.reserve({
        p_user: user,
        p_request: input.request_id,
        p_study: effectiveStudyId,
        p_action: input.action,
        p_hash: hash,
      });
    } catch {
      return reply({ error: 'gate_unavailable' }, 503);
    }
    if (reservation.error) {
      return reply(
        { error: reservation.error },
        reservation.error === 'premium_required'
          ? 402
          : reservation.error === 'ai_paused'
          ? 503
          : 409,
      );
    }
    if (reservation.cached) {
      return wantStream
        ? instantCachedSse(reservation.cached as Json)
        : reply(reservation.cached as Json);
    }
    if (reservation.reserved !== true) {
      return reply({ error: 'gate_unavailable' }, 503);
    }

    const requestId = String(input.request_id);

    // --- grounding ---------------------------------------------------------
    // Today's date always travels with the prompt. The owner's exam calendar
    // rides along when it exists, and a time-sensitive *doubt* also gets a few
    // cited news items. Every step is guarded: grounding degrades an answer, it
    // never turns into a 4xx/5xx. The replay hash above was computed from the
    // ORIGINAL payload, so replays still hit the request cache.
    let grounded = false;
    let sources = 0;
    // Option B (0026): the Hub runs the live lookup. Nothing is fetched here;
    // whether it actually searched is read back from the Hub's answer.
    let hubSearch = false;
    // Links the model was handed (RSS items) — none on the Hub-search path,
    // where the Hub's own links are read back from the answer instead.
    let citationGiven: string[] | null = null;
    // URLs that merely appeared in the conversation: the model may repeat them.
    const messageUrls = [
      ...new Set(
        (JSON.stringify(input.messages).match(/https?:\/\/[^\s"'\\]+/g) ?? [])
          .map((url) => url.replace(/[.,;:!?]+$/, '')),
      ),
    ];
    const sanitize = (
      data: Json,
      fallbackText = '',
      given: string[] | null = citationGiven,
    ): Json => sanitizeAnswer(data, fallbackText, given, messageUrls);
    const noteHubSearch = (data: Json): void => {
      // "Searched" without a single link is not grounding we can show.
      if (hubSearch && data.web_search === true) {
        sources = sourceLinks(data).length;
        grounded = sources > 0;
      }
    };
    // Reported as `x-teacher-ai-grounding`, so one curl tells which step ran
    // (date → +calendar → +news:N) and, as a short code, why the rest did not.
    let groundStage = 'date';
    const tagGrounded = (answer: Json): Json =>
      grounded ? { ...answer, grounded: true, sources } : answer;
    try {
      const today = formatToday();
      let addition = `${today}\n\n${sourceRule()}`;
      let settings: GroundSettings = {
        realtimeSearchEnabled: true,
        boardCalendarBn: '',
        boardCalendarEn: '',
        hubWebSearch: false,
      };
      try {
        settings = (await deps.settings?.()) ?? settings;
      } catch (error) {
        // Defaults keep the date; only the optional extras are lost.
        console.error('teacher_ai_settings_failed', String(error));
      }
      const lastUser = lastUserText(input.messages);
      const bengali = /[\u0980-\u09FF]/.test(lastUser);
      const calendar = renderCalendar(settings, bengali);
      if (calendar) {
        addition += `\n\n${calendar}`;
        groundStage = 'date+calendar';
      }
      if (
        input.action === 'doubt' &&
        settings.realtimeSearchEnabled &&
        isTimeSensitive(lastUser)
      ) {
        if (settings.hubWebSearch) {
          // Gemini's native Google Search grounding on the Hub's Google keys
          // (pinned: without a Google key the Hub would fall back to a slow
          // scraped search with no usable sources). The Hub returns
          // `web_search` and `sources` with the answer.
          payload = { ...payload, provider: 'google', web_search: true };
          hubSearch = true;
          groundStage += '+web:hub';
        } else {
          try {
            const query = buildSearchQuery(lastUser);
            const news = query ? await deps.ground?.(query) : null;
            if (news && news.items.length > 0) {
              addition += `\n\n${renderContext(news, today)}`;
              grounded = true;
              sources = news.items.length;
              citationGiven = news.items.map((item) => item.link);
              groundStage += `+news:${sources}`;
              if (news.cached) groundStage += ':cached';
            } else {
              groundStage += '+news:none';
              console.error('teacher_ai_news_empty', query);
            }
          } catch (error) {
            // never fail the request over grounding
            groundStage += '+news:error';
            console.error('teacher_ai_ground_failed', String(error));
          }
        }
      }
      payload = {
        ...payload,
        messages: mergeIntoSystem(payload.messages as unknown[], addition),
      };
    } catch (error) {
      // An ungrounded answer is still an answer.
      groundStage = `error:${
        String(error).replace(/[^A-Za-z0-9: ._()-]/g, '').slice(0, 90)
      }`;
      console.error('teacher_ai_grounding_failed', String(error));
    }
    // JSON replies are built after the Hub answered, so their header can say
    // whether the search happened; SSE headers go out before the first token.
    let groundHeaders = { 'x-teacher-ai-grounding': groundStage };

    if (hubSearch) {
      // One JSON call: the lookup runs inside the Hub, so streamed delivery
      // would begin before we know whether it worked — a searched answer is
      // delivered whole (meta + one delta + done) instead.
      let searched: Json | null = null;
      try {
        const searchPayload: Json = { ...payload };
        delete searchPayload.stream;
        const attempt = await deps.hub(searchPayload, WEB_SEARCH_TIMEOUT_MS);
        if (!attempt.ok) throw new Error(`status ${attempt.status}`);
        const parsed = (await attempt.json()) as Json;
        if (
          typeof parsed.text !== 'string' || !parsed.text.trim() ||
          parsed.text.length > 100000
        ) throw new Error('answer');
        searched = parsed;
        noteHubSearch(parsed);
        groundHeaders = {
          'x-teacher-ai-grounding': `${groundStage}:${
            grounded ? sources : 'none'
          }`,
        };
      } catch (error) {
        // Grounding degrades, it never fails the turn: answer without the lookup.
        console.error('teacher_ai_hub_search_failed', String(error));
        groundStage += ':fallback';
        hubSearch = false;
        grounded = false;
        sources = 0;
        delete payload.web_search;
        delete payload.provider;
        groundHeaders = { 'x-teacher-ai-grounding': groundStage };
      }
      if (searched) {
        const answer = tagGrounded(sanitize(searched));
        await deps.finish(requestId, user!, 'succeeded', answer);
        const meta: Json = {
          provider: answer.provider,
          model: answer.model,
          cached: false,
        };
        if (typeof answer.attempts === 'number') {
          meta.attempts = answer.attempts;
        }
        return wantStream
          ? instantSse(answer, groundHeaders, meta)
          : reply(answer, 200, groundHeaders);
      }
    }

    try {
      const upstream = await deps.hub(payload);
      if (!upstream.ok) throw new Error('upstream');
      const contentType = (upstream.headers.get('content-type') ?? '')
        .toLowerCase();

      if (
        wantStream && contentType.includes('text/event-stream') && upstream.body
      ) {
        const reader = upstream.body.getReader();
        const decoder = new TextDecoder();
        let buffer = '';
        let accumulated = '';
        let currentProvider = 'hub';
        let currentModel = '';
        let currentCached = false;
        let currentHedged = false;
        let doneAnswer: Json | null = null;
        let settled = false;

        const settleOnce = async (ok: boolean, ans: Json | null) => {
          if (settled) return;
          settled = true;
          await deps.finish(requestId, user!, ok ? 'succeeded' : 'failed', ans)
            .catch(() => {});
        };

        const readChunkWithTimeout = async (timeoutMs = 35000) => {
          let timer: ReturnType<typeof setTimeout> | undefined;
          try {
            return await Promise.race([
              reader.read(),
              new Promise<never>((_, reject) => {
                timer = setTimeout(
                  () => reject(new Error('stream_idle_timeout')),
                  timeoutMs,
                );
              }),
            ]);
          } finally {
            if (timer !== undefined) clearTimeout(timer);
          }
        };

        const processBlock = (
          block: string,
          controller: ReadableStreamDefaultController<Uint8Array>,
        ) => {
          if (!block.trim()) return;
          let eventName = 'message';
          const dataLines: string[] = [];
          for (const rawLine of block.split(/\r?\n/)) {
            if (rawLine.startsWith('event:')) {
              eventName = rawLine.slice(6).trim();
            } else if (rawLine.startsWith('data:')) {
              dataLines.push(rawLine.slice(5).trimStart());
            }
          }
          if (dataLines.length === 0) return;
          let parsed: Json;
          try {
            parsed = JSON.parse(dataLines.join('\n')) as Json;
          } catch {
            return;
          }

          if (eventName === 'meta') {
            if (typeof parsed.provider === 'string') {
              currentProvider = parsed.provider;
            }
            if (typeof parsed.model === 'string') currentModel = parsed.model;
            currentCached = parsed.cached === true;
            currentHedged = parsed.hedged === true;
            controller.enqueue(
              encodeSse('meta', {
                provider: currentProvider,
                model: currentModel,
                cached: currentCached,
                hedged: currentHedged,
                ...(typeof parsed.attempts === 'number'
                  ? { attempts: parsed.attempts }
                  : {}),
                ...(typeof parsed.preflight_ms === 'number'
                  ? { preflight_ms: parsed.preflight_ms }
                  : {}),
              }),
            );
          } else if (eventName === 'delta') {
            const chunk = typeof parsed.text === 'string' ? parsed.text : '';
            if (
              chunk.length > 0 && accumulated.length + chunk.length <= 100000
            ) {
              accumulated += chunk;
              controller.enqueue(encodeSse('delta', { text: chunk }));
            }
          } else if (eventName === 'done') {
            noteHubSearch(parsed);
            const answer = sanitize(parsed, accumulated);
            doneAnswer = answer;
            controller.enqueue(encodeSse('done', tagGrounded(answer)));
          } else if (eventName === 'error') {
            controller.enqueue(
              encodeSse('error', {
                error: { code: 'ai_unavailable', message: 'ai_unavailable' },
              }),
            );
          }
        };

        // IMPORTANT: Pump continuously inside `start()` with `while (true)`!
        // Using `pull()` with a single `reader.read()` deadlocks WHATWG
        // `ReadableStream` (`pullAgain = false`) whenever a TCP packet splits a
        // multi-byte Bangla SSE event across two chunks without `\n\n`.
        const stream = new ReadableStream<Uint8Array>({
          async start(controller) {
            try {
              while (true) {
                const { done, value } = await readChunkWithTimeout();
                if (done) break;
                buffer += decoder.decode(value, { stream: true });
                const blocks = buffer.split(/\r?\n\r?\n/);
                buffer = blocks.pop() ?? '';
                for (const block of blocks) {
                  processBlock(block, controller);
                }
              }

              buffer += decoder.decode();
              if (buffer.trim()) {
                for (const block of buffer.split(/\r?\n\r?\n/)) {
                  processBlock(block, controller);
                }
              }

              const finalText = (
                typeof doneAnswer?.text === 'string' && doneAnswer.text.trim()
                  ? String(doneAnswer.text)
                  : accumulated
              ).trim();
              if (finalText.length > 0 && finalText.length <= 100000) {
                const finalSafe = sanitize(
                  doneAnswer ?? {
                    provider: currentProvider,
                    model: currentModel,
                    cached: currentCached,
                    hedged: currentHedged,
                  },
                  finalText,
                );
                const tagged = tagGrounded(finalSafe);
                if (!doneAnswer) {
                  controller.enqueue(encodeSse('done', tagged));
                }
                await settleOnce(true, tagged);
              } else {
                await settleOnce(false, null);
              }
              try {
                controller.close();
              } catch {
                // already closed/cancelled
              }
            } catch {
              const trimmed = accumulated.trim();
              await settleOnce(
                trimmed.length > 0,
                trimmed.length > 0
                  ? tagGrounded(
                    sanitize(
                      { provider: currentProvider, model: currentModel },
                      trimmed,
                    ),
                  )
                  : null,
              );
              if (trimmed.length === 0) {
                try {
                  controller.enqueue(
                    encodeSse('error', {
                      error: {
                        code: 'ai_unavailable',
                        message: 'ai_unavailable',
                      },
                    }),
                  );
                } catch {
                  // ignore
                }
              }
              try {
                controller.close();
              } catch {
                // ignore
              }
            } finally {
              try {
                reader.releaseLock();
              } catch {
                // ignore
              }
            }
          },
          async cancel() {
            await reader.cancel().catch(() => {});
            const trimmed = accumulated.trim();
            await settleOnce(
              trimmed.length > 0,
              trimmed.length > 0
                ? tagGrounded(
                  sanitize(
                    { provider: currentProvider, model: currentModel },
                    trimmed,
                  ),
                )
                : null,
            );
          },
        });
        return new Response(stream, {
          status: 200,
          headers: { ...sseHeaders, ...groundHeaders },
        });
      }

      const data = (await upstream.json()) as Json;
      noteHubSearch(data);
      if (hubSearch) {
        groundHeaders = {
          'x-teacher-ai-grounding': `${groundStage}:${
            grounded ? sources : 'none'
          }`,
        };
      }
      if (
        typeof data.text !== 'string' || !data.text.trim() ||
        data.text.length > 100000
      ) {
        throw new Error('answer');
      }
      const answer = tagGrounded(sanitize(data));
      await deps.finish(requestId, user, 'succeeded', answer);
      return wantStream
        ? instantCachedSse(answer, groundHeaders)
        : reply(answer, 200, groundHeaders);
    } catch {
      // A dispatched attempt retains its reservation: unknown upstream billing
      // must not enable unlimited free retries. Replays never dispatch twice.
      await deps.finish(requestId, user, 'failed', null).catch(() => {});
      return reply({ error: 'ai_unavailable', attempted: true }, 502);
    }
  };
}
