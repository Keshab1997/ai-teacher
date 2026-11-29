type Json = Record<string, unknown>;
export interface TeacherGateDeps {
  authenticate: (jwt: string) => Promise<string | null>;
  reserve: (args: Json) => Promise<Json>;
  finish: (id: string, user: string, status: string, response: Json | null) => Promise<void>;
  hub: (payload: Json) => Promise<Response>;
  configured: () => boolean;
}
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization,apikey,content-type,x-client-info', 'Access-Control-Allow-Methods': 'POST,OPTIONS' };
const reply = (data: Json, status = 200) => new Response(JSON.stringify(data), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
const uuid = (v: unknown) => typeof v === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(v);
async function body(req: Request): Promise<Json> {
  const reader = req.body?.getReader(); if (!reader) throw new Error('body');
  let size = 0; const chunks: Uint8Array[] = [];
  try { while (true) { const { done, value } = await reader.read(); if (done) break; size += value.length; if (size > 6 * 1024 * 1024) throw new Error('size'); chunks.push(value); } }
  finally { await reader.cancel().catch(() => {}); }
  const buffer = new Uint8Array(size); let offset = 0; for (const chunk of chunks) { buffer.set(chunk, offset); offset += chunk.length; }
  return JSON.parse(new TextDecoder().decode(buffer));
}
function messages(value: unknown): { value: unknown[]; image: boolean } {
  if (!Array.isArray(value) || value.length < 1 || value.length > 80) throw new Error('messages');
  let text = 0, images = 0;
  for (const m of value) {
    if (!m || !['system','user','assistant'].includes(m.role)) throw new Error('role');
    if (typeof m.content === 'string') text += m.content.length;
    else if (Array.isArray(m.content) && m.content.length <= 4) {
      for (const p of m.content) {
        if (p?.type === 'text' && typeof p.text === 'string') text += p.text.length;
        else if (p?.type === 'image_url' && typeof p.image_url?.url === 'string' && /^data:image\/(jpeg|png);base64,[a-zA-Z0-9+/=]+$/.test(p.image_url.url)) images++;
        else throw new Error('part');
      }
    } else throw new Error('content');
  }
  if (text > 120000 || images > 1) throw new Error('budget');
  return { value, image: images === 1 };
}
export function makeTeacherHandler(deps: TeacherGateDeps) {
  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
    if (req.method !== 'POST') return reply({ error: 'method_not_allowed' }, 405);
    const jwt = req.headers.get('Authorization')?.match(/^Bearer (.+)$/i)?.[1];
    if (!jwt) return reply({ error: 'invalid_token' }, 401);
    let user: string | null;
    try { user = await deps.authenticate(jwt); } catch { return reply({ error: 'auth_unavailable' }, 503); }
    if (!user) return reply({ error: 'invalid_token' }, 401);
    if (!deps.configured()) return reply({ error: 'server_not_configured' }, 503);
    let input: Json, payload: Json;
    try {
      input = await body(req);
      if (!uuid(input.request_id) || !uuid(input.study_id) || !['inspect','scan','doubt'].includes(String(input.action))) throw new Error('request');
      const selected = messages(input.messages);
      // Model/tools/token budgets are server policy, never arbitrary client options.
      payload = { messages: selected.value, feature: selected.image ? 'ai_teacher_page' : 'ai_teacher_text', temperature: 0.4, max_tokens: 2048, cache: true };
    } catch { return reply({ error: 'invalid_request' }, 400); }
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify(payload)));
    const hash = Array.from(new Uint8Array(digest)).map(b => b.toString(16).padStart(2,'0')).join('');
    let reservation: Json;
    try { reservation = await deps.reserve({ p_user: user, p_request: input.request_id, p_study: input.study_id, p_action: input.action, p_hash: hash }); }
    catch { return reply({ error: 'gate_unavailable' }, 503); }
    if (reservation.error) return reply({ error: reservation.error }, reservation.error === 'premium_required' ? 402 : reservation.error === 'ai_paused' ? 503 : 409);
    if (reservation.cached) return reply(reservation.cached as Json);
    if (reservation.reserved !== true) return reply({ error: 'gate_unavailable' }, 503);
    try {
      const upstream = await deps.hub(payload);
      if (!upstream.ok) throw new Error('upstream');
      const data = await upstream.json();
      if (typeof data.text !== 'string' || !data.text.trim() || data.text.length > 100000) throw new Error('answer');
      const answer: Json = { text: data.text, provider: String(data.provider ?? 'hub'), model: String(data.model ?? ''), usage: data.usage ?? {} };
      await deps.finish(String(input.request_id), user, 'succeeded', answer);
      return reply(answer);
    } catch {
      // A dispatched attempt retains its reservation: unknown upstream billing
      // must not enable unlimited free retries. Replays never dispatch twice.
      await deps.finish(String(input.request_id), user, 'failed', null).catch(() => {});
      return reply({ error: 'ai_unavailable', attempted: true }, 502);
    }
  };
}
