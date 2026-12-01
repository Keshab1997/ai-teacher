// Pure grounding helpers for the teacher-ai Edge Function.
//
// No Deno.* APIs, no Supabase client, no I/O other than the injected `fetchImpl`:
// everything here runs under `deno test` with no network, and the same file is
// concatenated into the deployed single-body function (tool/bundle_teacher_ai.py).
//
// What it is for: Deepa must not invent today's date, an exam routine or a news
// headline. handler.ts stamps the real date into the system prompt, prefers the
// owner's exam calendar, and — only for a time-sensitive *doubt* — adds a few
// freshly fetched news items with their sources.

export interface NewsItem {
  title: string;
  link: string;
  source: string;
  published: string;
}

export interface GroundResult {
  items: NewsItem[];
  engine: 'google_news_rss';
  fetchedAt: string;
  /** Set by index.ts when the items came from `ai_search_cache`, not a live fetch. */
  cached?: boolean;
}

export interface GroundSettings {
  realtimeSearchEnabled: boolean;
  boardCalendarBn: string;
  boardCalendarEn: string;
  /** 0026: let the AI Key Hub run the live lookup (Gemini Google Search) instead of the RSS path. */
  hubWebSearch?: boolean;
}

export const GROUND_TEXT_LIMIT = 3500;

const KOLKATA = 'Asia/Kolkata';

function clip(text: string, max = GROUND_TEXT_LIMIT): string {
  if (text.length <= max) return text;
  return `${text.slice(0, Math.max(0, max - 1))}…`;
}

const WEEKDAYS = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];
const MONTHS = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
// India has no summer time: Kolkata is UTC+5:30 all year, so its clock is
// plain arithmetic and needs no time-zone database.
const KOLKATA_OFFSET_MS = 5.5 * 60 * 60 * 1000;
const pad2 = (value: number): string => String(value).padStart(2, '0');

/** "2026–27": the Indian academic year opens in June. */
function academicYearFor(year: number, month: number): string {
  const startYear = month >= 6 ? year : year - 1;
  return `${startYear}–${pad2((startYear + 1) % 100)}`;
}

/** "Tuesday, 1 December 2026, 16:05 IST (UTC+05:30, Asia/Kolkata). Academic year 2026–27." */
function todayLine(
  weekday: string,
  day: number,
  month: string,
  year: number,
  hour: string,
  minute: string,
  monthIndex: number,
): string {
  return `${weekday}, ${day} ${month} ${year}, ${hour}:${minute} IST ` +
    `(UTC+05:30, Asia/Kolkata). Academic year ${
      academicYearFor(year, monthIndex)
    }.`;
}

/**
 * The same line from UTC arithmetic alone — no Intl, no time-zone data. It is
 * the fallback for a runtime whose ICU lacks Asia/Kolkata, and the oracle the
 * Intl path is tested against.
 */
export function formatTodayManual(now = new Date()): string {
  const kolkata = new Date(now.getTime() + KOLKATA_OFFSET_MS);
  return todayLine(
    WEEKDAYS[kolkata.getUTCDay()],
    kolkata.getUTCDate(),
    MONTHS[kolkata.getUTCMonth()],
    kolkata.getUTCFullYear(),
    pad2(kolkata.getUTCHours()),
    pad2(kolkata.getUTCMinutes()),
    kolkata.getUTCMonth() + 1,
  );
}

/** Today in the student's time zone (Kolkata). Never throws. */
export function formatToday(now = new Date()): string {
  try {
    const parts = new Intl.DateTimeFormat('en-GB', {
      timeZone: KOLKATA,
      weekday: 'long',
      day: 'numeric',
      month: 'long',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    }).formatToParts(now);
    const pick = (type: string): string =>
      parts.find((part) => part.type === type)?.value ?? '';
    const monthIndex = Number(
      new Intl.DateTimeFormat('en-GB', { timeZone: KOLKATA, month: 'numeric' })
        .format(now),
    );
    const year = Number(pick('year'));
    const day = Number(pick('day'));
    const hour = pick('hour');
    if (!(year > 2000 && monthIndex >= 1 && day >= 1)) throw new Error('intl');
    // Some ICU builds print "24" for midnight under hour12: false.
    return todayLine(
      pick('weekday'),
      day,
      pick('month'),
      year,
      hour === '24' ? '00' : pad2(Number(hour)),
      pad2(Number(pick('minute'))),
      monthIndex,
    );
  } catch {
    return formatTodayManual(now);
  }
}

// --- time sensitivity -------------------------------------------------------

// Bengali has no word boundaries to lean on, so these are plain substrings.
const STRONG_BENGALI = [
  'রুটিন',
  'সময়সূচি',
  'সময়সূচি',
  'পরীক্ষার তারিখ',
  'তারিখ',
  'ফলাফল',
  'রেজাল্ট',
  'খবর',
  'নিউজ',
  'সাম্প্রতিক',
  'আজ',
  'এখন',
  'বর্তমান',
  'বাজারদর',
  'আবহাওয়া',
  'আবহাওয়া',
  'কবে',
];
// Bengali has no \b for its letters: "কাল" on its own is "tomorrow", but inside
// "কালো", "কালে", "সময়কাল" it is just a syllable — so it needs letter lookarounds.
const STRONG_BENGALI_WORD = /(?:^|[^\u0980-\u09FF])কাল(?![\u0980-\u09FF])/;

// English words are matched whole; "routine" must not fire on "routinely".
const STRONG_ENGLISH = [
  /\badmit\s*cards?\b/,
  /\bexam\s+dates?\b/,
  /\broutines?\b/,
  /\bschedules?\b/,
  /\btimetables?\b/,
  /\bnews\b/,
  /\blatest\b/,
  /\btoday\b/,
  /\btonight\b/,
  /\btomorrow\b/,
  /\bweather\b/,
  /\bprice\s+of\b/,
  /\bwho\s+is\s+the\b/,
  /\bwhen\s+is\b/,
];

const STRONG_YEAR = /(?:\b20(?:2[5-9]|30)\b|২০(?:২[5-9]|৩০))/;

/**
 * Is this question about *now* — a date, an exam routine, a result, the news?
 *
 * "পরীক্ষা / exam / test / পড়া / study" are deliberately absent: they describe
 * studying, not "what is happening today", so "পরীক্ষার জন্য কীভাবে পড়বো" and
 * "explain photosynthesis" stay ungrounded and cost nothing. So are the bare
 * English words "result", "current" and "date" — chapter words in science and
 * maths ("electric current", "the result is 42"); a result question still fires
 * through "news", "latest", "when is" or the year.
 */
export function isTimeSensitive(text: string): boolean {
  const recent = String(text ?? '').slice(-600);
  if (!recent.trim()) return false;
  if (STRONG_YEAR.test(recent)) return true;
  if (STRONG_BENGALI.some((word) => recent.includes(word))) return true;
  if (STRONG_BENGALI_WORD.test(recent)) return true;
  return STRONG_ENGLISH.some((pattern) => pattern.test(recent));
}

/** A search string Google News understands: no markdown, one line, ≤ 120 chars. */
export function buildSearchQuery(text: string): string {
  let query = String(text ?? '')
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/`[^`]*`/g, ' ')
    .replace(/[*_>#|]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  query = query
    .replace(/^[\p{P}\p{S}\s]+/u, '')
    .replace(/[\p{P}\p{S}\s]+$/u, '')
    .trim();
  if (query.length > 120) {
    const cut = query.slice(0, 120);
    const boundary = cut.lastIndexOf(' ');
    query = (boundary >= 40 ? cut.slice(0, boundary) : cut).trim();
  }
  return query;
}

// --- Google News RSS --------------------------------------------------------

const NAMED_ENTITIES: Record<string, string> = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
  nbsp: ' ',
};

function fromCodePoint(value: number): string {
  try {
    return String.fromCodePoint(value);
  } catch {
    return '';
  }
}

export function decodeEntities(text: string): string {
  return String(text ?? '')
    .replace(
      /&#x([0-9a-f]+);/gi,
      (_, hex: string) => fromCodePoint(parseInt(hex, 16)),
    )
    .replace(/&#(\d+);/g, (_, dec: string) => fromCodePoint(parseInt(dec, 10)))
    .replace(
      /&([a-z]+);/gi,
      (whole, name: string) =>
        Object.prototype.hasOwnProperty.call(NAMED_ENTITIES, name.toLowerCase())
          ? NAMED_ENTITIES[name.toLowerCase()]
          : whole,
    );
}

const stripTags = (text: string): string =>
  String(text ?? '').replace(/<[^>]*>/g, '');

function tagText(item: string, tag: string): string {
  const match = item.match(
    new RegExp(`<${tag}\\b[^>]*>([\\s\\S]*?)</${tag}>`, 'i'),
  );
  return match ? decodeEntities(stripTags(match[1])).trim() : '';
}

/**
 * Whatever of the feed parses, in feed order, deduped by title. Never throws:
 * a truncated or malformed document yields the items that did arrive.
 */
export function parseGoogleNewsRss(xml: string): NewsItem[] {
  const items: NewsItem[] = [];
  try {
    const blocks = String(xml ?? '').match(/<item\b[\s\S]*?<\/item>/gi) ?? [];
    const seen = new Set<string>();
    for (const block of blocks) {
      const title = tagText(block, 'title');
      let link = tagText(block, 'link');
      if (!link) {
        // Atom-style <link href="…"/> shows up in some feeds.
        const href = block.match(/<link\b[^>]*href="([^"]+)"/i);
        link = href ? decodeEntities(href[1]).trim() : '';
      }
      if (!title || !link) continue;
      const key = title.toLowerCase().replace(/\s+/g, ' ').trim();
      if (seen.has(key)) continue;
      seen.add(key);
      items.push({
        title,
        link,
        source: tagText(block, 'source'),
        published: tagText(block, 'pubDate'),
      });
    }
  } catch {
    // Tolerate anything: half a feed is better than a failed request.
  }
  return items;
}

const RSS_HEADERS = {
  accept: 'application/rss+xml, application/xml;q=0.9, text/xml;q=0.8',
};

function feedUrl(query: string, bengali: boolean): string {
  const locale = bengali ? 'hl=bn&gl=IN&ceid=IN:bn' : 'hl=en&gl=IN&ceid=IN:en';
  return `https://news.google.com/rss/search?q=${
    encodeURIComponent(query)
  }&${locale}`;
}

function publishedMs(item: NewsItem): number {
  const ms = Date.parse(item.published);
  return Number.isNaN(ms) ? Number.NaN : ms;
}

function mergeFeeds(bengali: NewsItem[], english: NewsItem[]): NewsItem[] {
  const seen = new Set<string>();
  const bn: NewsItem[] = [];
  const en: NewsItem[] = [];
  for (const item of bengali) {
    const key = item.title.toLowerCase().replace(/\s+/g, ' ').trim();
    if (seen.has(key)) continue;
    seen.add(key);
    bn.push(item);
  }
  for (const item of english) {
    const key = item.title.toLowerCase().replace(/\s+/g, ' ').trim();
    if (seen.has(key)) continue;
    seen.add(key);
    en.push(item);
  }
  // Alternate the two editions so a student sees Bengali and English coverage.
  const interleaved: NewsItem[] = [];
  for (let i = 0; i < Math.max(bn.length, en.length); i++) {
    if (i < bn.length) interleaved.push(bn[i]);
    if (i < en.length) interleaved.push(en[i]);
  }
  const trimmed = interleaved.slice(0, 6);
  // Newest first only when every surviving item carries a usable date.
  if (trimmed.every((item) => !Number.isNaN(publishedMs(item)))) {
    return [...trimmed].sort((a, b) => publishedMs(b) - publishedMs(a));
  }
  return trimmed;
}

/**
 * Both editions in parallel; one failing feed still answers, both failing (or
 * an empty result) is `null`. This function never throws.
 */
export async function fetchGoogleNews(
  query: string,
  opts: { fetchImpl?: typeof fetch; timeoutMs?: number; now?: Date } = {},
): Promise<GroundResult | null> {
  const cleaned = String(query ?? '').trim();
  if (!cleaned) return null;
  const fetchImpl = opts.fetchImpl ?? fetch;
  const timeoutMs = opts.timeoutMs ?? 4000;
  const now = opts.now ?? new Date();
  try {
    const settled = await Promise.allSettled([
      (async () => {
        const response = await fetchImpl(feedUrl(cleaned, true), {
          signal: AbortSignal.timeout(timeoutMs),
          headers: RSS_HEADERS,
        });
        if (!response?.ok) return [];
        return parseGoogleNewsRss(await response.text());
      })(),
      (async () => {
        const response = await fetchImpl(feedUrl(cleaned, false), {
          signal: AbortSignal.timeout(timeoutMs),
          headers: RSS_HEADERS,
        });
        if (!response?.ok) return [];
        return parseGoogleNewsRss(await response.text());
      })(),
    ]);
    const items = mergeFeeds(
      settled[0].status === 'fulfilled' ? settled[0].value : [],
      settled[1].status === 'fulfilled' ? settled[1].value : [],
    );
    if (items.length === 0) return null;
    return { items, engine: 'google_news_rss', fetchedAt: now.toISOString() };
  } catch {
    return null;
  }
}

// --- prompt blocks ----------------------------------------------------------

/**
 * The one rule that keeps the 'সূত্র / Sources' list honest: the model may only
 * repeat items it was handed (numbered news links, the owner's exam calendar,
 * the official board sites) and must leave the list out when it used none.
 * Before this, Deepa "cited" things like "রিয়েল-টাইম সিস্টেম ক্যালেন্ডার" — a
 * source name of its own invention — for answers that only used the date line.
 */
export function sourceRule(): string {
  return "Source rule: a 'সূত্র / Sources' list may contain ONLY items given in this " +
    "context (the numbered links, the owner's exam calendar, or the official board sites " +
    'named here), copied exactly, and only those you actually used. Never invent a source ' +
    'name, title or URL. Never write a URL, a 【…】 marker or a [n] citation of your own: ' +
    'when you are not pointing at a link given above, write plain prose with no citation ' +
    "markers at all. If the answer used none of them — for example it only needed today's " +
    'date — write no sources list at all.';
}

/** Official board sites named in every grounded prompt — never treated as invented. */
export const OFFICIAL_BOARD_SITES = [
  'https://wbbse.wb.gov.in',
  'https://wbchse.wb.gov.in',
];

/** Normalised form for comparing a written URL with one the app handed over. */
function normaliseUrl(url: string): string {
  return url
    .trim()
    .replace(/[)\]>"'.,;:!?।]+$/, '')
    .replace(/\/+$/, '')
    .toLowerCase();
}

// 'সূত্র:', '**Sources**', '- Reference:', 'উৎস' … as a short line of its own.
// … followed by a colon or nothing: 'উৎস বলছে যে …' is prose, not a heading.
const SOURCES_HEADING =
  /^(?:\*\*|__)?\s*[*•\-]?\s*(?:\*\*|__)?\s*(?:সূত্র(?:সমূহ|মালা)?|তথ্যসূত্র|উৎস|sources?|references?)(?![A-Za-z\u0980-৿])(?:\s*(?:\*\*|__)?\s*[:：].*|\s*(?:\*\*|__)?\s*)$/i;
const LIST_LINE = /^(?:\*\*|__)?\s*(?:[*•\-]|\d+[.)]|[✓✔→])/;

/**
 * Deterministic half of the source rule: whatever the model writes, only links
 * that were handed to it may survive. Drops 【…】 markers, markdown links and
 * bare URLs outside `allowed`; when nothing was given to cite it also drops
 * [n] markers and a trailing sources block. Deltas already streamed cannot be
 * recalled, but every `done` event and JSON answer passes through here.
 */
export function stripInventedCitations(
  text: string,
  allowed: string[],
  hasGivenLinks: boolean,
): string {
  if (!/https?:\/\/|【|\[\d{1,2}\]|সূত্র|উৎস|source/i.test(text)) return text;
  const allowedSet = new Set(
    allowed.map(normaliseUrl).filter((url) => url !== ''),
  );
  const ok = (url: string) => allowedSet.has(normaliseUrl(url));
  let out = text.replace(
    /【([^【】\n]{1,600})】/g,
    (marker: string, inner: string) => {
      const url = inner.trim();
      return /^https?:\/\//i.test(url) && ok(url) ? marker : '';
    },
  );
  out = out.replace(
    /\[([^\]\n]{1,200})\]\((https?:\/\/[^\s)]+)\)/g,
    (link: string, _title: string, url: string) => ok(url) ? link : '',
  );
  out = out.replace(
    /https?:\/\/[^\s<>"'‘’“”】）)\]]+/gi,
    (url) => ok(url) ? url : '',
  );
  if (!hasGivenLinks) {
    out = out.replace(/\s*\[\d{1,2}\]/g, '');
    out = cutTrailingSourcesBlock(out);
  }
  if (out === text) return text;
  return out
    .replace(/^\s*[*•\-]\s*$/gm, '')
    .replace(/[ \t]{2,}/g, ' ')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

/** Removes a trailing 'সূত্র / Sources' heading and the list lines under it. */
function cutTrailingSourcesBlock(text: string): string {
  const lines = text.split('\n');
  let heading = -1;
  for (let index = lines.length - 1; index >= 0; index--) {
    const line = lines[index].trim();
    if (line === '') continue;
    if (SOURCES_HEADING.test(line) && line.length <= 80) {
      heading = index;
      break;
    }
    // Only short list-like lines may sit between the heading and the end.
    if (line.length > 160 || !LIST_LINE.test(line)) break;
  }
  return heading >= 0 ? lines.slice(0, heading).join('\n') : text;
}

export function renderContext(result: GroundResult, today: string): string {
  const header =
    `Real-time context (fetched just now, ${today}). Use it ONLY for questions about dates, ` +
    `exam routines, results, news or current events. Cite the items you use inline as [1], [2] ` +
    `and apply the 'সূত্র / Sources' rule below. If these items do not answer the question, ` +
    `say plainly ` +
    `that you could not confirm it and point to the official board site — never invent dates ` +
    `or facts. Official sites: WBBSE https://wbbse.wb.gov.in · WBCHSE https://wbchse.wb.gov.in`;
  const lines = (result?.items ?? []).slice(0, 6).map((item, index) => {
    const meta = [item.source.trim(), item.published.trim()].filter((part) =>
      part !== ''
    );
    const middle = meta.length > 0 ? `${meta.join(', ')} — ` : '';
    return `[${index + 1}] ${item.title} — ${middle}${item.link}`;
  });
  return clip([header, ...lines].join('\n'));
}

export function renderCalendar(
  settings: GroundSettings,
  bengali: boolean,
): string {
  const bengaliText = String(settings?.boardCalendarBn ?? '').trim();
  const englishText = String(settings?.boardCalendarEn ?? '').trim();
  const chosen = bengali
    ? bengaliText || englishText
    : englishText || bengaliText;
  if (!chosen) return '';
  return 'Exam calendar published by the school/board (authoritative — prefer it over ' +
    `anything else for exam dates; if a date is not listed, say so):\n${
      clip(chosen)
    }`;
}

// --- message plumbing -------------------------------------------------------

type MessageLike = Record<string, unknown>;

/**
 * Returns a shallow clone of `messages` with `addition` folded into the first
 * system message (string content, or the first text part of a parts array).
 * The input array and the message inside it are never mutated.
 */
export function mergeIntoSystem(
  messages: unknown[],
  addition: string,
): unknown[] {
  const input = Array.isArray(messages) ? messages : [];
  const out = input.slice();
  const index = out.findIndex(
    (message) =>
      !!message && typeof message === 'object' &&
      (message as MessageLike).role === 'system',
  );
  if (index < 0) {
    out.unshift({ role: 'system', content: addition });
    return out;
  }
  const message = out[index] as MessageLike;
  const content = message.content;
  if (typeof content === 'string') {
    const joined = content.length > 0 ? `${content}\n\n${addition}` : addition;
    out[index] = { ...message, content: joined };
    return out;
  }
  if (Array.isArray(content)) {
    const parts = content.slice();
    const textIndex = parts.findIndex(
      (part) =>
        !!part && typeof part === 'object' &&
        (part as MessageLike).type === 'text',
    );
    if (textIndex >= 0) {
      const part = parts[textIndex] as MessageLike;
      parts[textIndex] = {
        ...part,
        text: `${String(part.text ?? '')}\n\n${addition}`,
      };
    } else {
      parts.unshift({ type: 'text', text: addition });
    }
    out[index] = { ...message, content: parts };
    return out;
  }
  out[index] = { ...message, content: addition };
  return out;
}

/** sha256 hex of the normalised query — the `ai_search_cache` primary key. */
export async function cacheKey(query: string): Promise<string> {
  const normalised = String(query ?? '').toLowerCase().replace(/\s+/g, ' ')
    .trim();
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(normalised),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}
