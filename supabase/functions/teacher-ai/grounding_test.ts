// Unit tests for the pure grounding module — no network, no Deno.* APIs.
//   deno test supabase/functions/teacher-ai/grounding_test.ts
import { makeTeacherHandler, type TeacherGateDeps } from './handler.ts';
import {
  buildSearchQuery,
  cacheKey,
  fetchGoogleNews,
  formatToday,
  formatTodayManual,
  type GroundResult,
  type GroundSettings,
  isTimeSensitive,
  mergeIntoSystem,
  parseGoogleNewsRss,
  renderCalendar,
  renderContext,
  sourceRule,
  stripInventedCitations,
} from './grounding.ts';

// A tiny local assert keeps this file runnable offline (no jsr/std download).
function assertEquals<T>(actual: T, expected: T, message = ''): void {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) {
    throw new Error(`${message}\n  expected: ${b}\n  actual:   ${a}`);
  }
}
function assertTrue(value: unknown, message = 'expected a truthy value'): void {
  if (!value) throw new Error(message);
}
function assertFalse(value: unknown, message = 'expected a falsy value'): void {
  if (value) throw new Error(message);
}

const SETTINGS: GroundSettings = {
  realtimeSearchEnabled: true,
  boardCalendarBn: '',
  boardCalendarEn: '',
};

// --- formatToday ------------------------------------------------------------

Deno.test('formatToday pins the Kolkata clock and the academic year', () => {
  // 10:30 UTC is 16:00 IST (UTC+05:30) — the clock really is shifted, not copied.
  const today = formatToday(new Date('2026-12-01T10:30:00Z'));
  assertEquals(
    today,
    'Tuesday, 1 December 2026, 16:00 IST (UTC+05:30, Asia/Kolkata). Academic year 2026–27.',
  );
  assertTrue(
    formatToday(new Date('2026-12-01T00:00:00Z')).includes(
      'Tuesday, 1 December 2026, 05:30 IST',
    ),
  );

  // January–May still belong to the academic year that opened last June.
  const spring = formatToday(new Date('2026-03-15T04:00:00Z'));
  assertTrue(spring.startsWith('Sunday, 15 March 2026, 09:30 IST'), spring);
  assertTrue(spring.includes('Academic year 2025–26'), spring);

  // June opens the new year.
  assertTrue(
    formatToday(new Date('2027-06-01T06:30:00Z')).includes(
      'Academic year 2027–28',
    ),
  );
  assertTrue(
    formatToday(new Date('2030-01-31T20:00:00Z')).includes(
      'Academic year 2029–30',
    ),
  );
});

Deno.test('formatTodayManual is the Intl-free twin of formatToday', () => {
  // The same instant, from UTC arithmetic alone.
  assertEquals(
    formatTodayManual(new Date('2026-12-01T10:30:00Z')),
    'Tuesday, 1 December 2026, 16:00 IST (UTC+05:30, Asia/Kolkata). Academic year 2026–27.',
  );
  // Midnight in Kolkata is 18:30 UTC the previous day — the date must flip.
  assertTrue(
    formatTodayManual(new Date('2026-11-30T18:30:00Z')).startsWith(
      'Tuesday, 1 December 2026, 00:00 IST',
    ),
  );
  // Two years in 7-hour steps: every wall-clock hour, both academic-year
  // halves, leap day — the Intl path and the arithmetic path must agree.
  for (
    let ms = Date.parse('2026-01-01T00:00:00Z');
    ms < Date.parse('2028-01-01T00:00:00Z');
    ms += 7 * 60 * 60 * 1000
  ) {
    const now = new Date(ms);
    assertEquals(formatTodayManual(now), formatToday(now), now.toISOString());
  }
});

// --- isTimeSensitive --------------------------------------------------------

Deno.test('isTimeSensitive fires on dates, routines, results and news', () => {
  const yes = [
    'মাধ্যমিক ২০২৭ পরীক্ষার রুটিন কবে প্রকাশ হবে?',
    'when is the madhyamik exam 2027 routine published?',
    'আজ কত তারিখ?',
    'what is the latest news on the HS result',
    'will tomorrow be a holiday for the school?',
    'কাল স্কুল বন্ধ থাকবে?',
    'what is the weather in Kolkata today',
  ];
  for (const text of yes) {
    assertTrue(isTimeSensitive(text), `should ground: ${text}`);
  }
});

Deno.test('isTimeSensitive ignores study questions and plain maths', () => {
  const no = [
    'photosynthesis ব্যাখ্যা করো',
    'explain this page',
    'পরীক্ষার জন্য কীভাবে পড়বো',
    'solve x^2-5x+6=0',
    'what is electric current?',
    'the result is 42, but why?',
    'কালো বস্তু বিকিরণ করে কেন?',
    'বিদ্যুৎ প্রবাহ কাকে বলে?',
    '',
  ];
  for (const text of no) {
    assertFalse(isTimeSensitive(text), `should not ground: ${text}`);
  }
});

Deno.test('isTimeSensitive only looks at the last 600 characters', () => {
  const stale = `আজ ${'গাছের পাতা সম্পর্কে বলো '.repeat(60)}photosynthesis ব্যাখ্যা করো`;
  assertTrue(stale.length > 600, 'the trigger word sits outside the window');
  assertFalse(
    isTimeSensitive(stale),
    'the stale head must not trigger grounding',
  );
  assertTrue(
    isTimeSensitive(`${'গাছের পাতা '.repeat(80)}আজ কত তারিখ?`),
    'a fresh tail does',
  );
});

// --- buildSearchQuery -------------------------------------------------------

Deno.test('buildSearchQuery strips markdown, collapses spaces, cuts at 120', () => {
  assertEquals(
    buildSearchQuery('  **মাধ্যমিক ২০২৭ রুটিন**  '),
    'মাধ্যমিক ২০২৭ রুটিন',
  );
  assertEquals(
    buildSearchQuery('# When is the   HS result   out?'),
    'When is the HS result out',
  );
  const long = buildSearchQuery(
    `what is the latest news about ${'exam '.repeat(40)}`,
  );
  assertTrue(long.length <= 120, `too long: ${long.length}`);
  assertFalse(long.endsWith(' '), 'no trailing space');
  assertEquals(buildSearchQuery(''), '');
});

// --- parseGoogleNewsRss -----------------------------------------------------

const FEED = `<?xml version="1.0"?><rss><channel>
  <item>
    <title>মাধ্যমিক পরীক্ষার রুটিন প্রকাশ &amp; ডাউনলোড</title>
    <link>https://news.google.com/rss/articles/aaa</link>
    <pubDate>Mon, 01 Dec 2026 10:00:00 GMT</pubDate>
    <source url="https://wbbse.wb.gov.in">WBBSE</source>
  </item>
  <item>
    <title>Madhyamik routine out &#39;officially&#39; &quot;now&quot;</title>
    <link>https://news.google.com/rss/articles/bbb</link>
    <pubDate>Mon, 01 Dec 2026 09:00:00 GMT</pubDate>
  </item>
  <item>
    <title>No link here</title>
    <pubDate>Mon, 01 Dec 2026 08:00:00 GMT</pubDate>
  </item>
  <item>
    <title>মাধ্যমিক পরীক্ষার রুটিন প্রকাশ &amp; ডাউনলোড</title>
    <link>https://news.google.com/rss/articles/ccc</link>
    <pubDate>Mon, 01 Dec 2026 07:00:00 GMT</pubDate>
  </item>
</channel></rss>`;

Deno.test('parseGoogleNewsRss decodes entities, drops linkless items, dedupes titles', () => {
  const items = parseGoogleNewsRss(FEED);
  assertEquals(
    items.length,
    2,
    'linkless item and duplicate title are dropped',
  );
  assertEquals(items[0].title, 'মাধ্যমিক পরীক্ষার রুটিন প্রকাশ & ডাউনলোড');
  assertEquals(items[0].link, 'https://news.google.com/rss/articles/aaa');
  assertEquals(items[0].source, 'WBBSE');
  assertEquals(items[0].published, 'Mon, 01 Dec 2026 10:00:00 GMT');
  assertEquals(items[1].title, `Madhyamik routine out 'officially' "now"`);
  assertEquals(items[1].source, '');
});

Deno.test('parseGoogleNewsRss survives malformed XML', () => {
  assertEquals(parseGoogleNewsRss('<rss><channel><item><title>half'), []);
  assertEquals(parseGoogleNewsRss(''), []);
  assertEquals(parseGoogleNewsRss('<rss></rss>'), []);
});

// --- fetchGoogleNews --------------------------------------------------------

function rssFor(items: Array<[string, string, string]>): string {
  return `<rss><channel>${
    items
      .map(
        ([title, link, date]) =>
          `<item><title>${title}</title><link>${link}</link><pubDate>${date}</pubDate>` +
          `<source url="https://example.com">Source</source></item>`,
      )
      .join('')
  }</channel></rss>`;
}

const BN_FEED = rssFor([
  ['বাংলা এক', 'https://n/1', 'Mon, 01 Dec 2026 10:00:00 GMT'],
  ['বাংলা দুই', 'https://n/2', 'Mon, 01 Dec 2026 09:00:00 GMT'],
  ['বাংলা তিন', 'https://n/3', 'Mon, 01 Dec 2026 08:00:00 GMT'],
  ['বাংলা চার', 'https://n/4', 'Mon, 01 Dec 2026 07:00:00 GMT'],
]);
const EN_FEED = rssFor([
  ['English one', 'https://n/5', 'Mon, 01 Dec 2026 06:30:00 GMT'],
  ['English two', 'https://n/6', 'Mon, 01 Dec 2026 06:00:00 GMT'],
  ['English three', 'https://n/7', 'Mon, 01 Dec 2026 05:00:00 GMT'],
  ['বাংলা এক', 'https://n/8', 'Mon, 01 Dec 2026 04:00:00 GMT'], // duplicate title
]);

Deno.test('fetchGoogleNews merges both editions, dedupes, caps at six', async () => {
  const calls: string[] = [];
  const fetchImpl = ((url: string | URL | Request) => {
    const href = String(url);
    calls.push(href);
    const body = href.includes('ceid=IN:bn') ? BN_FEED : EN_FEED;
    return Promise.resolve(new Response(body, { status: 200 }));
  }) as typeof fetch;

  const result = await fetchGoogleNews('মাধ্যমিক রুটিন', { fetchImpl });
  assertTrue(result !== null, 'both feeds parsed');
  const ground = result as GroundResult;
  assertEquals(ground.engine, 'google_news_rss');
  assertTrue(
    ground.items.length <= 6,
    `too many items: ${ground.items.length}`,
  );
  const titles = ground.items.map((item) => item.title);
  assertEquals(
    titles.filter((title) => title === 'বাংলা এক').length,
    1,
    'deduped',
  );
  assertTrue(titles.includes('English one'), 'the English edition contributes');
  // Newest first when every item is dated.
  const dates = ground.items.map((item) => Date.parse(item.published));
  assertEquals(dates, [...dates].sort((a, b) => b - a));
  assertTrue(
    calls.every((href) =>
      href.startsWith('https://news.google.com/rss/search?q=')
    ),
  );
  assertEquals(calls.length, 2, 'one request per edition, in parallel');
});

Deno.test('fetchGoogleNews keeps the surviving feed when one rejects', async () => {
  const fetchImpl =
    ((url: string | URL | Request) =>
      String(url).includes('ceid=IN:bn')
        ? Promise.reject(new Error('bn down'))
        : Promise.resolve(
          new Response(EN_FEED, { status: 200 }),
        )) as typeof fetch;
  const result = await fetchGoogleNews('madhyamik routine', { fetchImpl });
  assertTrue(result !== null);
  assertTrue((result as GroundResult).items.length > 0);
});

Deno.test('fetchGoogleNews returns null when both feeds fail or are empty', async () => {
  const rejects = (() => Promise.reject(new Error('down'))) as typeof fetch;
  assertEquals(await fetchGoogleNews('routine', { fetchImpl: rejects }), null);

  const notOk =
    (() =>
      Promise.resolve(new Response('nope', { status: 503 }))) as typeof fetch;
  assertEquals(await fetchGoogleNews('routine', { fetchImpl: notOk }), null);

  const empty = (() =>
    Promise.resolve(
      new Response('<rss><channel></channel></rss>', { status: 200 }),
    )) as typeof fetch;
  assertEquals(await fetchGoogleNews('routine', { fetchImpl: empty }), null);
  assertEquals(await fetchGoogleNews('', { fetchImpl: rejects }), null);
});

Deno.test('fetchGoogleNews swallows aborts', async () => {
  const aborting = ((_url: string | URL | Request, init?: RequestInit) => {
    // A real fetch rejects with the abort reason once the signal fires.
    return new Promise<Response>((_resolve, reject) => {
      const signal = init?.signal;
      const fail = () => reject(new DOMException('aborted', 'AbortError'));
      if (!signal) return fail();
      if (signal.aborted) return fail();
      signal.addEventListener('abort', fail, { once: true });
    });
  }) as typeof fetch;
  assertEquals(
    await fetchGoogleNews('routine', { fetchImpl: aborting, timeoutMs: 10 }),
    null,
  );
});

// --- renderContext / renderCalendar ----------------------------------------

const GROUND: GroundResult = {
  engine: 'google_news_rss',
  fetchedAt: '2026-12-01T10:30:00.000Z',
  items: [
    {
      title: 'Madhyamik 2027 routine published',
      link: 'https://news.google.com/rss/articles/aaa',
      source: 'WBBSE',
      published: 'Mon, 01 Dec 2026 10:00:00 GMT',
    },
    {
      title: 'HS result date announced',
      link: 'https://news.google.com/rss/articles/bbb',
      source: '',
      published: '',
    },
  ],
};

Deno.test('renderContext numbers the items and names the official boards', () => {
  const today = formatToday(new Date('2026-12-01T10:30:00Z'));
  const block = renderContext(GROUND, today);
  assertTrue(block.includes('[1]'), 'numbered sources');
  assertTrue(
    block.includes('[2] Madhyamik 2027 routine published'.slice(4)) ||
      block.includes('HS result date announced'),
  );
  assertTrue(block.includes('https://wbbse.wb.gov.in'));
  assertTrue(block.includes('https://wbchse.wb.gov.in'));
  assertTrue(block.includes(today), 'the date travels with the context');
  assertTrue(block.includes('সূত্র / Sources'));
  assertTrue(block.length <= 3500, `too long: ${block.length}`);
});

Deno.test('renderContext stays inside 3500 chars for a fat feed', () => {
  const fat: GroundResult = {
    engine: 'google_news_rss',
    fetchedAt: '2026-12-01T10:30:00.000Z',
    items: Array.from({ length: 6 }, (_, index) => ({
      title: `${index} ${'খুব বড় শিরোনাম '.repeat(40)}`,
      link: 'https://news.google.com/rss/articles/xxxx',
      source: 'Source',
      published: 'Mon, 01 Dec 2026 10:00:00 GMT',
    })),
  };
  const block = renderContext(fat, 'Tuesday, 1 December 2026');
  assertTrue(block.length <= 3500, `too long: ${block.length}`);
});

Deno.test('renderCalendar prefers the student language and falls back', () => {
  assertEquals(
    renderCalendar(SETTINGS, true),
    '',
    'nothing configured, nothing added',
  );
  assertEquals(renderCalendar(SETTINGS, false), '');

  const both: GroundSettings = {
    realtimeSearchEnabled: true,
    boardCalendarBn: 'মাধ্যমিক: ২০ ফেব্রুয়ারি ২০২৭',
    boardCalendarEn: 'Madhyamik: 20 February 2027',
  };
  assertTrue(renderCalendar(both, true).includes('মাধ্যমিক: ২০ ফেব্রুয়ারি ২০২৭'));
  assertTrue(
    renderCalendar(both, false).includes('Madhyamik: 20 February 2027'),
  );
  assertTrue(renderCalendar(both, true).includes('authoritative'));

  const onlyEnglish: GroundSettings = {
    ...SETTINGS,
    boardCalendarEn: 'Madhyamik: 20 Feb',
  };
  assertTrue(
    renderCalendar(onlyEnglish, true).includes('Madhyamik: 20 Feb'),
    'falls back to en',
  );
  const onlyBengali: GroundSettings = {
    ...SETTINGS,
    boardCalendarBn: 'মাধ্যমিক: ২০ ফেব্রু',
  };
  assertTrue(
    renderCalendar(onlyBengali, false).includes('মাধ্যমিক'),
    'falls back to bn',
  );

  const longCalendar: GroundSettings = {
    ...SETTINGS,
    boardCalendarEn: 'x'.repeat(5000),
  };
  const rendered = renderCalendar(longCalendar, false);
  const body = rendered.slice(rendered.indexOf('\n') + 1);
  assertTrue(body.length <= 3500, `calendar body too long: ${body.length}`);
});

// --- mergeIntoSystem -------------------------------------------------------

Deno.test('mergeIntoSystem appends to a string system message', () => {
  const input = [
    { role: 'system', content: 'You are Deepa.' },
    { role: 'user', content: 'hi' },
  ];
  const merged = mergeIntoSystem(input, 'Today is Tuesday.');
  assertEquals(merged[0], {
    role: 'system',
    content: 'You are Deepa.\n\nToday is Tuesday.',
  });
  assertEquals(
    input[0],
    { role: 'system', content: 'You are Deepa.' },
    'input untouched',
  );
  assertEquals(input.length, 2);
});

Deno.test('mergeIntoSystem appends to the first text part of a parts array', () => {
  const input = [
    {
      role: 'system',
      content: [
        { type: 'text', text: 'You are Deepa.' },
        { type: 'text', text: 'Be brief.' },
      ],
    },
    { role: 'user', content: 'hi' },
  ];
  const merged = mergeIntoSystem(input, 'Today.') as Array<
    Record<string, unknown>
  >;
  const parts = merged[0].content as Array<Record<string, string>>;
  assertEquals(parts[0], { type: 'text', text: 'You are Deepa.\n\nToday.' });
  assertEquals(
    parts[1],
    { type: 'text', text: 'Be brief.' },
    'other parts untouched',
  );
  assertEquals(
    (input[0].content as Array<Record<string, string>>)[0].text,
    'You are Deepa.',
  );
});

Deno.test('mergeIntoSystem inserts a system message when there is none', () => {
  const input = [{ role: 'user', content: 'hi' }];
  const merged = mergeIntoSystem(input, 'Today is Tuesday.') as Array<
    Record<string, unknown>
  >;
  assertEquals(merged.length, 2);
  assertEquals(merged[0], { role: 'system', content: 'Today is Tuesday.' });
  assertEquals(input.length, 1, 'input array not mutated');
});

// --- cacheKey --------------------------------------------------------------

Deno.test('cacheKey is a stable sha256 of the normalised query', async () => {
  const a = await cacheKey('Madhyamik   Routine 2027');
  const b = await cacheKey('  madhyamik routine 2027 ');
  assertEquals(a, b, 'case and whitespace do not matter');
  assertEquals(a.length, 64);
  assertTrue(/^[0-9a-f]{64}$/.test(a), 'lowercase hex');
  const other = await cacheKey('hs result 2027');
  assertTrue(a !== other);
});

// --- handler wiring ---------------------------------------------------------
// The handler is dependency-injected, so grounding can be exercised end to end
// with no network and no database.

const REQUEST_BODY = {
  request_id: '20000000-0000-4000-8000-000000000001',
  study_id: '20000000-0000-4000-8000-000000000002',
  action: 'doubt',
  messages: [
    { role: 'system', content: 'You are Deepa.' },
    { role: 'user', content: 'মাধ্যমিক ২০২৭ পরীক্ষার রুটিন কবে?' },
  ],
};

function handlerDeps(
  overrides: Partial<TeacherGateDeps> = {},
): TeacherGateDeps {
  return {
    authenticate: async () => 'user-1',
    configured: () => true,
    reserve: async () => ({ reserved: true }),
    finish: async () => {},
    hub: async () => Response.json({ text: 'উত্তর', usage: {} }),
    ...overrides,
  };
}

function teacherRequest(overrides: Record<string, unknown> = {}): Request {
  return new Request('https://test/teacher-ai', {
    method: 'POST',
    headers: { Authorization: 'Bearer verified-jwt' },
    body: JSON.stringify({ ...REQUEST_BODY, ...overrides }),
  });
}

Deno.test('handler grounds a time-sensitive doubt and tags the answer', async () => {
  let sent: Record<string, unknown> | null = null;
  const queries: string[] = [];
  const handler = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: 'মাধ্যমিক: ২০ ফেব্রুয়ারি ২০২৭',
      boardCalendarEn: 'Madhyamik: 20 February 2027',
      hubWebSearch: false,
    }),
    ground: async (query) => {
      queries.push(query);
      return GROUND;
    },
    hub: async (payload) => {
      sent = payload;
      return Response.json({ text: 'উত্তর', usage: {} });
    },
  }));

  const response = await handler(teacherRequest());
  assertEquals(response.status, 200);
  assertEquals(
    response.headers.get('x-teacher-ai-build'),
    '__TEACHER_AI_BUILD__',
  );
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+calendar+news:2',
    'the header names every step that ran',
  );
  const answer = await response.json();
  assertEquals(answer.grounded, true, 'the answer says it was grounded');
  assertEquals(answer.sources, 2);
  assertEquals(queries.length, 1, 'exactly one search');
  assertTrue(
    queries[0].includes('রুটিন'),
    'the search query is the student question',
  );

  const messages =
    (sent as unknown as { messages: Array<Record<string, unknown>> }).messages;
  const system = String(messages[0].content);
  assertTrue(
    system.startsWith('You are Deepa.'),
    'the client system prompt is kept',
  );
  assertTrue(
    system.includes('Academic year'),
    "today's date travels with the prompt",
  );
  assertTrue(
    system.includes('মাধ্যমিক: ২০ ফেব্রুয়ারি ২০২৭'),
    'the Bengali calendar wins',
  );
  assertTrue(system.includes('[1]'), 'news is cited');
  assertTrue(
    system.includes('Never invent a source'),
    'the source rule travels with grounded answers',
  );
  assertEquals(
    messages.length,
    2,
    'no extra message is prepended when one system exists',
  );
});

Deno.test('the source rule is part of every prompt, date stage included', async () => {
  let sent: Record<string, unknown> | null = null;
  const handler = makeTeacherHandler(handlerDeps({
    hub: async (payload) => {
      sent = payload;
      return Response.json({ text: 'উত্তর', usage: {} });
    },
  }));
  const response = await handler(teacherRequest({
    messages: [{ role: 'user', content: 'photosynthesis ব্যাখ্যা করো' }],
  }));
  assertEquals(response.headers.get('x-teacher-ai-grounding'), 'date');
  const messages =
    (sent as unknown as { messages: Array<Record<string, unknown>> }).messages;
  const system = String(messages[0].content);
  assertTrue(system.includes('Source rule:'), 'the rule is there');
  assertTrue(
    system.includes('write no sources list at all'),
    'and when to omit it',
  );
  assertTrue(
    system.includes('Never invent a source'),
    'and it forbids inventions',
  );
  assertTrue(
    system.includes('no citation markers at all'),
    'and it forbids home-made citation markers',
  );
  assertTrue(sourceRule().includes('সূত্র'), 'the rule names the Bangla heading');
});

Deno.test('hub web search: requested instead of RSS, answer tagged from the hub', async () => {
  let sent: Record<string, unknown> | null = null;
  let rss = 0;
  const handler = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: true,
    }),
    ground: async () => {
      rss++;
      return GROUND;
    },
    hub: async (payload) => {
      sent = payload;
      return Response.json({
        text: 'উত্তর',
        web_search: true,
        sources: [
          { title: 'WBBSE routine', url: 'https://wbbse.wb.gov.in/x' },
          { title: 'bad', url: 'javascript:alert(1)' },
          { title: 'Anandabazar', url: 'https://anandabazar.com/y' },
        ],
      });
    },
  }));
  const response = await handler(teacherRequest());
  assertEquals((sent as unknown as { web_search?: boolean }).web_search, true);
  assertEquals(
    (sent as unknown as { provider?: string }).provider,
    'google',
    'the lookup is pinned to the Google keys (Gemini Google Search grounding)',
  );
  assertEquals(
    (sent as unknown as { stream?: boolean }).stream,
    undefined,
    'the searched call is JSON — delivered whole, so a failure can fall back',
  );
  assertEquals(rss, 0, 'the RSS path is skipped when the Hub searches');
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+web:hub:2',
    'the JSON header says how many hub sources came back',
  );
  const answer = await response.json();
  assertEquals(answer.grounded, true);
  assertEquals(answer.sources, 2);
  assertEquals(
    answer.source_links.length,
    2,
    'only http(s) links pass through',
  );
  assertEquals(answer.source_links[0].url, 'https://wbbse.wb.gov.in/x');
  assertTrue(
    String(
      (sent as unknown as { messages: Array<Record<string, unknown>> })
        .messages[0]
        .content,
    )
      .includes('Source rule:'),
    'the source rule still travels with a hub-searched prompt',
  );
});

Deno.test('hub web search: a hub that did not search leaves the answer plain', async () => {
  const handler = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: true,
    }),
    hub: async () => Response.json({ text: 'উত্তর', web_search: false }),
  }));
  const response = await handler(teacherRequest());
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+web:hub:none',
  );
  const answer = await response.json();
  assertEquals(answer.grounded, undefined);
  assertEquals(answer.source_links, undefined);
});

Deno.test('hub web search is off when the switch is off, and on the SSE path too', async () => {
  const off = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: false,
    }),
    ground: async () => GROUND,
    hub: async (payload) => {
      assertEquals(
        (payload as unknown as { web_search?: boolean }).web_search,
        undefined,
      );
      return Response.json({ text: 'উত্তর' });
    },
  }));
  assertEquals(
    (await off(teacherRequest())).headers.get('x-teacher-ai-grounding'),
    'date+news:2',
  );
  // A streaming client gets the searched answer whole: meta, one delta, done.
  let streamedPayload: Record<string, unknown> | null = null;
  const sse = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: true,
    }),
    hub: async (payload) => {
      streamedPayload = payload;
      return Response.json({
        text: 'রুটিন',
        provider: 'google',
        model: 'gemini-2.5-flash',
        attempts: 3,
        web_search: true,
        sources: [{ title: 't', url: 'https://a.b/c' }],
      });
    },
  }));
  const streamed = await sse(teacherRequest({ stream: true }));
  assertTrue(
    streamed.headers.get('content-type')?.includes('text/event-stream') ??
      false,
    'still an SSE reply',
  );
  assertEquals(
    streamed.headers.get('x-teacher-ai-grounding'),
    'date+web:hub:1',
    'the SSE header now carries the count too (it goes out after the answer)',
  );
  assertEquals(
    (streamedPayload as unknown as { stream?: boolean }).stream,
    undefined,
    'the Hub call itself is not streamed',
  );
  const body = await streamed.text();
  assertTrue(body.includes('event: meta'), 'meta first');
  assertTrue(body.includes('"grounded":true'), 'the done event is tagged');
  assertTrue(body.includes('"sources":1'), 'with the hub source count');
  assertTrue(body.includes('https://a.b/c'), 'and the links');
  assertEquals(body.match(/event: done/g)?.length, 1, 'exactly one done');
});

Deno.test('hub web search: a failed lookup falls back to a plain answer', async () => {
  const sent: Record<string, unknown>[] = [];
  const handler = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: true,
    }),
    hub: async (payload) => {
      sent.push(payload);
      return payload.web_search === true
        ? new Response('all keys exhausted', { status: 503 })
        : Response.json({ text: 'সাধারণ উত্তর', usage: {} });
    },
  }));
  const response = await handler(teacherRequest());
  assertEquals(response.status, 200, 'the turn still gets an answer');
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+web:hub:fallback',
  );
  const answer = await response.json();
  assertEquals(answer.text, 'সাধারণ উত্তর');
  assertEquals(answer.grounded, undefined);
  assertEquals(sent.length, 2, 'search, then plain');
  assertEquals(sent[1].web_search, undefined, 'the retry carries no search');
  assertEquals(sent[1].provider, undefined, 'and no pinned provider');
});

Deno.test('hub web search: an empty searched answer falls back as well', async () => {
  const calls: boolean[] = [];
  const handler = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: true,
    }),
    hub: async (payload) => {
      calls.push(payload.web_search === true);
      return payload.web_search === true
        ? Response.json({ text: '' })
        : Response.json({ text: 'plain' });
    },
  }));
  const response = await handler(teacherRequest({ stream: true }));
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+web:hub:fallback',
  );
  const body = await response.text();
  assertTrue(body.includes('event: done'), 'the plain answer still streams');
  assertTrue(body.includes('plain'), 'with the plain text');
  assertEquals(calls, [true, false]);
});

Deno.test('hub web search: searched with zero links is not grounding', async () => {
  const handler = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: true,
    }),
    hub: async () =>
      Response.json({ text: 'উত্তর', web_search: true, sources: [] }),
  }));
  const response = await handler(teacherRequest());
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+web:hub:none',
  );
  const answer = await response.json();
  assertEquals(answer.grounded, undefined, 'no link, no grounded badge');
});

Deno.test('invented citations never reach the student', async () => {
  const invented =
    'রুটিন প্রকাশিত হয়েছে【https://made-up.example/routine】 [1](https://x.y/z) ' +
    'আরও দেখুন https://invented.example/page। [1] অফিসিয়াল: https://wbbse.wb.gov.in/\n\n' +
    'সূত্র:\n- রিয়েল-টাইম সিস্টেম ক্যালেন্ডার\n- https://last.example/x';
  // Nothing was given: every link, marker and the sources block go.
  const plain = makeTeacherHandler(handlerDeps({
    hub: async () => Response.json({ text: invented }),
  }));
  const a = await (await plain(teacherRequest({
    messages: [{ role: 'user', content: 'photosynthesis ব্যাখ্যা করো' }],
  }))).json();
  assertEquals(
    a.text,
    'রুটিন প্রকাশিত হয়েছে আরও দেখুন অফিসিয়াল: https://wbbse.wb.gov.in/',
  );
  // Given RSS links survive with their [1]; inventions still go.
  const rss = makeTeacherHandler(handlerDeps({
    settings: async () => ({
      realtimeSearchEnabled: true,
      boardCalendarBn: '',
      boardCalendarEn: '',
      hubWebSearch: false,
    }),
    ground: async () => GROUND,
    hub: async () =>
      Response.json({
        text:
          'রুটিন [1] প্রকাশিত【https://news.google.com/rss/articles/aaa】 তথ্য: https://news.google.com/rss/articles/bbb ' +
          'এবং https://fabricated.example/a নয়। সূত্র:\n- [1] WBBSE — https://news.google.com/rss/articles/aaa',
      }),
  }));
  const b = await (await rss(teacherRequest())).json();
  assertEquals(
    b.text,
    'রুটিন [1] প্রকাশিত【https://news.google.com/rss/articles/aaa】 তথ্য: https://news.google.com/rss/articles/bbb ' +
      'এবং নয়। সূত্র:\n- [1] WBBSE — https://news.google.com/rss/articles/aaa',
  );
  // The streamed `done` text is cleaned the same way.
  const streamed = makeTeacherHandler(handlerDeps({
    hub: async () =>
      new Response(
        'event: delta\ndata: {"text":"দেখুন 【https://fake.example/1】"}\n\n' +
          `event: done\ndata: ${JSON.stringify({ text: invented })}\n\n`,
        { headers: { 'content-type': 'text/event-stream' } },
      ),
  }));
  const body = await (await streamed(teacherRequest({
    stream: true,
    messages: [{ role: 'user', content: 'photosynthesis ব্যাখ্যা করো' }],
  }))).text();
  assertTrue(!body.includes('made-up'), 'no invented link in done');
  assertTrue(!body.includes('রিয়েল-টাইম সিস্টেম'), 'no invented sources block');
  assertTrue(body.includes('https://wbbse.wb.gov.in/'), 'official site kept');
});

Deno.test('stripInventedCitations keeps given links and drops the rest', () => {
  const given = ['https://a.b/c'];
  assertEquals(
    stripInventedCitations(
      'দেখুন https://a.b/c। এবং https://a.b/c/ (একই)',
      given,
      true,
    ),
    'দেখুন https://a.b/c। এবং https://a.b/c/ (একই)',
    'trailing slash / punctuation tolerated',
  );
  assertEquals(
    stripInventedCitations(
      '【https://a.b/c】 ok 【https://no.pe/x】 gone',
      given,
      true,
    ),
    '【https://a.b/c】 ok  gone'.replace('  ', ' '),
  );
  assertEquals(
    stripInventedCitations(
      '[t](https://no.pe/x) and [u](https://a.b/c)',
      given,
      true,
    ),
    'and [u](https://a.b/c)',
  );
  assertEquals(
    stripInventedCitations('কোনো লিংক নেই, শুধু কথা।', given, false),
    'কোনো লিংক নেই, শুধু কথা।',
    'untouched when there is nothing to strip',
  );
  assertEquals(
    stripInventedCitations(
      'উত্তর [2]\n\n**Sources:**\n1. first\n2. second',
      [],
      false,
    ),
    'উত্তর',
  );
  assertEquals(
    stripInventedCitations('উত্তর\nউৎস বলছে যে এটি ঠিক।', [], false),
    'উত্তর\nউৎস বলছে যে এটি ঠিক।',
    'a prose line starting with উৎস is not a heading when text follows',
  );
});

Deno.test('handler marks a search-cache hit in the grounding header', async () => {
  const handler = makeTeacherHandler(handlerDeps({
    ground: async () => ({ ...GROUND, cached: true }),
    hub: async () => Response.json({ text: 'উত্তর', usage: {} }),
  }));
  const response = await handler(teacherRequest());
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+news:2:cached',
    'a second student asking the same thing is answered from the cache',
  );
  assertEquals((await response.json()).grounded, true);
});

Deno.test('handler leaves study questions and non-doubts alone', async () => {
  const queries: string[] = [];
  const handler = makeTeacherHandler(handlerDeps({
    ground: async (query) => {
      queries.push(query);
      return GROUND;
    },
  }));

  const studyResponse = await handler(teacherRequest({
    messages: [{ role: 'user', content: 'photosynthesis ব্যাখ্যা করো' }],
  }));
  assertEquals(studyResponse.headers.get('x-teacher-ai-grounding'), 'date');
  const study = await studyResponse.json();
  assertEquals(study.grounded, undefined);
  assertEquals(queries.length, 0, 'no search for a plain study question');

  const scan = await (await handler(teacherRequest({ action: 'scan' }))).json();
  assertEquals(scan.grounded, undefined, 'only doubts get real-time context');
  assertEquals(queries.length, 0);
});

Deno.test('handler survives broken settings and a throwing search', async () => {
  const handler = makeTeacherHandler(handlerDeps({
    settings: () => Promise.reject(new Error('app_config down')),
    ground: () => Promise.reject(new Error('news down')),
  }));
  const response = await handler(teacherRequest());
  assertEquals(response.status, 200, 'grounding never fails a request');
  assertEquals(
    response.headers.get('x-teacher-ai-grounding'),
    'date+news:error',
    'the date survives, the failed search is reported',
  );
  const answer = await response.json();
  assertEquals(answer.text, 'উত্তর');
  assertEquals(answer.grounded, undefined);
});

Deno.test('OPTIONS and error replies carry the build stamp', async () => {
  const handler = makeTeacherHandler(handlerDeps());
  const preflight = await handler(
    new Request('https://test/teacher-ai', { method: 'OPTIONS' }),
  );
  assertEquals(
    preflight.headers.get('x-teacher-ai-build'),
    '__TEACHER_AI_BUILD__',
  );
  const unauthorized = await handler(
    new Request('https://test/teacher-ai', { method: 'POST' }),
  );
  assertEquals(unauthorized.status, 401);
  assertEquals(
    unauthorized.headers.get('x-teacher-ai-build'),
    '__TEACHER_AI_BUILD__',
  );
});

Deno.test('grounding does not change the replay hash', async () => {
  const hashes: string[] = [];
  const run = async (settings?: GroundSettings): Promise<void> => {
    const handler = makeTeacherHandler(handlerDeps({
      reserve: async (args) => {
        hashes.push(String(args.p_hash));
        return { reserved: true };
      },
      ...(settings ? { settings: async () => settings } : {}),
      ground: async () => GROUND,
    }));
    await handler(teacherRequest());
  };
  await run();
  await run({
    realtimeSearchEnabled: true,
    boardCalendarBn: 'x',
    boardCalendarEn: 'y',
  });
  assertEquals(hashes.length, 2);
  assertEquals(
    hashes[0],
    hashes[1],
    'the hash is computed before grounding is added',
  );
});
