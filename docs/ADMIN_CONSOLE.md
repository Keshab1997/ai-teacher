# AI Teacher — Admin Console

Everything the admin console does, how it is built, how to look at it without
credentials, and the work split for the next batch. Read this once before
touching `lib/screens/admin/**` or `lib/services/admin*`.

## এক নজরে (Bangla summary)

- **অ্যাডমিন কনসোল** = Settings → *Admin console*। ৮টা ট্যাব: Overview, Students,
  Plans, Usage, API keys, App config, Promos, Server।
- **ঢোকার তিনটা পথ:** (১) Supabase অ্যাকাউন্ট যার `profiles.role = admin`
  (`admin_emails` allowlist), (২) dev build-এ `ADMIN_EMAILS` +
  `ADMIN_PASSCODE_SHA256` dart-define, (৩) **নতুন — sample-data preview**:
  কোনো login ছাড়াই পুরো কনসোল নকল ডেটা দিয়ে খোলে; সার্ভারে কিছু যায় না।
- **দেখার লিংক (ওয়েব প্রিভিউ):**
  `https://keshab1997.github.io/ai-teacher/preview/main/?admin=demo`
  — অথবা Settings → Admin console → *Open sample-data preview*।
- **Student ID নিয়ম:** প্রতিটা লিস্টে নামের পাশে ছোট ID চিপ
  (`ID 3F9C1E2A` = UUID-র প্রথম ৮ হেক্স অক্ষর)। পুরো UUID ট্যাপ করলে শিটে
  কপি করা যায়। সার্চে এই prefix দিয়েও খোঁজা যায়।
- **লোকাল স্ক্রিনশট:** `python3 tool/local_screenshots.py --shot admin,admin_students,admin_plans,admin_usage`
- **পরের ব্যাচ:** ৪ জন worker — A Students, B Plans+Usage, C Overview+Promos+Server,
  D SQL/RPC backend। বিস্তারিত §10।

---

## 1. What it is

The admin console is the owner's control room inside the app: who the students
are, who pays, how much AI they burn, what the free tier allows, which promo
codes exist, and whether the server side is healthy. It is reached from
**Settings → Admin console** (`lib/screens/settings_screen.dart` →
`AdminGateScreen` → `AdminHomeScreen`).

Security boundary, in one sentence: **the client never decides who is an
admin.** `AdminGateScreen` only *asks* the server (`public.is_admin()`), every
SQL function the console calls is `security definer` and re-checks
`is_admin()`, and the `admin-config` Edge Function re-checks it again before
writing. A patched client gains nothing; the console is a convenience, not the
gate.

### Three ways in

| Path | How | Where it applies |
|---|---|---|
| **Supabase session** (production) | Sign in with an account whose email is in `public.admin_emails` (`0005_admin_allowlist.sql`, currently `keshabsarkar2018@gmail.com`). `handle_new_user()` sets `profiles.role = 'admin'`. The gate calls `POST /rest/v1/rpc/is_admin` with the JWT; on `true` it attaches the token. | Any build with `SUPABASE_URL` + `SUPABASE_ANON_KEY`, including the web preview |
| **Dev passcode** | `--dart-define=ADMIN_EMAILS=a@b.com` + `--dart-define=ADMIN_PASSCODE_SHA256=<sha256>`. Both must match (`AdminService.verifyDevAccess`). Local only: no server session, so Students/Plans/Usage show *Server session needed*. | Dev builds before auth is wired |
| **Sample-data preview** (new) | No credentials. Every RPC is answered by `AdminDemoData` on the device — zero network. Opened by the web link `?admin=demo`, the define `ADMIN_DEMO=true`, or the gate's *Open sample-data preview* button. | Anywhere; meant for the web preview and for reviewers/agents without an admin account |

The preview is harmless by construction: `AdminConsoleService.demo` never
constructs an HTTP client, `AdminService.saveSettings` returns after the local
write, and a plum banner (`AdminDemoBanner`) sits above the tabs saying the data
is made up. Locking the console clears the preview flag.

## 2. Seeing the console

**Web (GitHub Pages preview of `main`):**
`https://keshab1997.github.io/ai-teacher/preview/main/?admin=demo`
opens the preview console directly (`main.dart` reads the query parameter).
Without the parameter, Settings → Admin console shows the gate with the
preview button (web builds always offer it: `AdminService.demoAvailable`).

**Offline screenshots** (`flutter test` renders the real widgets on the demo
scope — no CI, no server):

```bash
python3 tool/local_screenshots.py --shot admin                  # Overview
python3 tool/local_screenshots.py --shot admin_students         # Students tab
python3 tool/local_screenshots.py --shot admin_plans,admin_usage,admin_promos,admin_config,admin_gate
```

Shots live in `tool/screenshots/shot_registry.dart`; the `admin_*` shots use a
`TeacherServices` scope whose `admin.enableDemoMode()` was called.

**With real data:** sign in as the owner account in the web preview or on a
phone build, then Settings → Admin console. The console stays unlocked for the
session; the server re-checks every call.

## 3. Design

### Layout

`AdminHomeScreen` = `DefaultTabController(length: 8)` → `AppBar` with a
scrollable `TabBar` + a **Lock** icon, then a `Column` of
[`AdminDemoBanner` if preview] and the `TabBarView`. Each tab is a screen or a
private tab widget:

| # | Tab | Widget | File |
|---|---|---|---|
| 0 | Overview | `_OverviewTab` | `admin_home_screen.dart` |
| 1 | Students | `AdminUsersScreen` | `admin_users_screen.dart` |
| 2 | Plans | `AdminSubscriptionsScreen` | `admin_subscriptions_screen.dart` |
| 3 | Usage | `AdminUsageScreen` | `admin_usage_screen.dart` |
| 4 | API keys | `_KeysTab` | `admin_home_screen.dart` |
| 5 | App config | `_ConfigTab` | `admin_home_screen.dart` |
| 6 | Promos | `_PromosTab` | `admin_home_screen.dart` |
| 7 | Server | `_ServerTab` | `admin_home_screen.dart` |

### Visual language

The console borrows the app's palette (`lib/theme/app_theme.dart`):
`AppColors.indigo` (primary / scans), `mint` (premium / doubts), `marigold`
(warning), `coral` (error / tokens), `plum` (preview / platform), `cream`
(explanatory notes), `inkSoft` (secondary text). Surfaces are white cards with
16–18 px radius on a light background; the dark theme is supported through
`Theme.of(context).colorScheme.surface`.

Shared widgets (`lib/screens/admin/admin_console_widgets.dart`):

| Widget | Use |
|---|---|
| `AdminNeedsSession` | "Server session needed" explainer for server tabs without a console |
| `AdminDemoBanner` | plum strip: *Sample-data preview — every student and number here is made up* |
| `AdminServerView<T>` | `FutureBuilder` wrapper: spinner → error card (special-cases *not admin*) → builder |
| `AdminChip` | small rounded label (`PRO`, `play`, `12 pages`…) |
| `AdminStudentIdChip` | monospace `ID 3F9C1E2A` next to a name; long-press copies the full UUID |
| `AdminSectionCard` | white card with optional title row |
| `AdminBarChart` | two-series bar chart (scans vs doubts), no dependency |
| `formatCompact`, `formatDay`, `formatDayShort` | `1.2k`, `12 Nov 2026`, `12/11` |

Rules of thumb: one primary action per row (the rest lives in the sheet), numbers
compacted, dates without `intl`, every list row is tappable and opens a bottom
sheet with the full record.

### The student-id rule

> **Every place a student appears, the name and the id appear together.**

* The id shown is `studentShortId(uuid)` = the UUID's first eight hex digits,
  upper-case, no dashes — `3F9C1E2A`. Readable out loud, typeable into search.
* Rows: name (bold) · `AdminStudentIdChip` · status chip (`PRO`). Subtitle:
  email (if any) · class · pages · AI calls · tokens · joined.
* Sheets: short id chip **and** the full UUID in monospace with *Copy student id*.
* Nameless students read `Student 3F9C1E2A`, never `Student 3f9c1e` (the old
  `substring(0, 6)` fallback also crashed on a short id).
* Server search (`admin_users_page.p_query`) matches name, email, class **and
  the id prefix** (`replace(id::text,'-','') ilike '<query>%'`).

## 4. Tabs, functions, data

### Overview (tab 0)

Server dashboard (`admin_dashboard()`) — Students, New 7d, Premium share,
Pages, Scans / Doubts today, Tokens today / 7d, Active 7d — a 7-day
`AdminBarChart` (scans vs doubts) and the recent-activity feed
(`admin_recent_activity()`: scans, doubts, sign-ups with name + id); the
device counters (saved pages, scans/doubts today, plan, AI Key Hub) sit
below as a secondary row. Sections that need 0020 hide on `unavailable`.

### Students (tab 1) — `admin_users_page` + `admin_set_subscription`

Search box (400 ms debounce, matches name / email / class / id prefix), sort
menu (Newest / Most AI 30d / Name), filter chips All / Premium / Free / New 7d,
result + premium count chips, `RefreshIndicator`, **Load more** (page size 100,
`offset`). Row = avatar initial, name, `AdminStudentIdChip`, `PRO`, subtitle
with email, class, pages, AI calls, tokens, joined date. Tap → sheet: name,
full id, email, role badge, board, plan / platform / pages / calls / tokens
chips, plan end, last activity, custom expiry (7/30/90/365 days or a date),
**Grant**, **Revoke premium**, *Copy id*, *Copy email*.

**Bulk:** long-press a row (or the *Select* icon) → checkboxes; header
*N selected* · *All loaded / None* · *Done*; bottom bar **Grant 30 days** /
**Revoke premium** → confirm dialog naming every student with their id chip →
one `admin_set_subscription` per student **in order, sequentially** (progress
`2 / 5…`), then a snackbar, or a dialog listing the rows that failed. The
grant rule is the sheet's: 30 days from the plan end on file when that is
later, otherwise from today.

### Plans (tab 2) — `admin_list_subscriptions` + `admin_set_subscription`

Expiry presets *Valid now* (default) / *Expiring ≤ 7 d* / *Expiring ≤ 30 d* /
*Expired* / *No expiry* / *All* — client-side over `subscriptions(onlyActive:
false, limit: 200)`; mini-stats *Valid now*, *Rows shown*, *From Play*, "Mix by
plan & platform"; rows with `AdminStudentIdChip`, email, plan id, platform
chip, expiry, `ACTIVE` / *Expired* state. Row actions: **Extend 30 d**,
**Revoke** (confirm dialog warns the Play purchase is not cancelled).
**Export CSV** writes the rows on screen (`user_id,name,email,plan_id,
platform,is_active,expires_at`) to the clipboard with a preview sheet.

### Usage (tab 3) — `admin_dashboard` + `admin_usage_daily` + `admin_usage_top_users`

Range chips 7 / 14 / 30 / 90 days; stats *Students*, *Premium*, *Active 7d*,
*Tokens 7d*, *Scans today*, *Pages saved*; `AdminBarChart` of scans vs doubts
(dense charts drop the bar gap and keep ≤ 8 day labels); **Export CSV** for the
daily series. "Heaviest users" top-10 with `AdminStudentIdChip` and `PRO`;
tap → drill-down sheet: the ledger row **plus the student's profile** fetched
with `users(query: id, limit: 1)` — email (copy), class + board, joined, plan /
platform / expiry, last active, pages, AI calls — and a per-student summary;
**Export CSV** for the list. A "How this is measured" note stays at the end.

### API keys (tab 4)

Status banner for the AI proxy, a tile that opens the **AI Key Hub dashboard**
(`AppConfig.aiHubDashboardUrl`), and the rule that provider keys never live in
this app (`docs/AI_KEY_HUB_SETUP.md`). Read-only by design.

### App config (tab 5) — Edge Function `admin-config` → `app_config`

Form for the one `app_config` row: welcome video URL, notice banner (en/bn),
free scans/doubts per day, maintenance mode, AI enabled + off-message (en/bn),
premium tab enabled, paywall buttons, home title/tagline (en/bn), login
title/subtitle (en/bn), guest login, real-time news lookup switch + exam
calendar (bn/en) that the teacher-ai function injects into Deepa's prompt
(0022). Below the form, a **Recent Deepa answers** list shows the newest 20
Deepa answers from `admin_recent_ai_requests()` (migration 0025) — student
(name + id), action, grounding + latency — so the owner can see what the
tutor answered without any logs. **Save configuration** writes locally,
then `POST /functions/v1/admin-config` with the admin JWT
(`ALLOWED_KEYS` in the function must list every column — a column missing there
is silently dropped), then `remoteConfig.adopt(...)` so the device updates
immediately. *Gaps:* no "last saved by/at" display. Saves write a `config.update` audit
row carrying the changed keys (visible in the Audit tab) once the updated
function is deployed.

### Promos (tab 6) — local generator + `promo_codes` on the server

Pick 1/5/10/25 → **Generate** `AIT-XXXX-XXXX` codes → **Store on server**
(`admin_promo_create` — hashes with SHA-256, one `promo.create` audit row);
the codes are shown once with *Copy*. Below: the stored list from
`admin_promo_list()` — code, note, created, redeemed by **name + id**, when —
with **Revoke** per code (`admin_promo_revoke`). Sections hide on
`unavailable` (project without 0020); the generator alone still works.

### Audit (tab 7) — `admin_audit_list`

Who did what: rows = coloured action chip (`premium.grant` mint,
`premium.revoke` coral, `promo.create` indigo, `promo.revoke` marigold,
`config.update` grey), the student's name + `AdminStudentIdChip` (or a plain
summary such as *Promo codes created*), `actor · date · time`, and the
`detail` line (`active=true; expires_at=…`). Filter chips All / Premium /
Promos / Config, limit chips 30 / 100 / 500, `RefreshIndicator`. Hides with a
note on `unavailable` (no 0020). *Gaps:* no export, no per-student filter.

### Server (tab 8)

**Database schema** card — `admin_server_info()`: ✓ *Database up to date ·
latest migration `admin_server_info` (`2026…`) · N applied · Postgres 17*,
or ✓ *database is ahead of this build* (newest name differs), or ⚠ *0020
applied, `0021_admin_server_info.sql` missing* (`serverInfo()` unavailable but
`ping()` answers), or ✗ *console RPCs missing — apply 0020, then 0021*; retry
re-runs the check and the ping. Then the live **Supabase reachable · N ms**
row (`admin_ping()`), the four static status rows (AI Key Hub, Supabase,
Server-gated AI, Play Billing products) and the AI Key Hub note.

## 5. Data layer (Supabase)

| Table | Purpose | Who writes |
|---|---|---|
| `profiles` | one row per auth user: `display_name`, `class_level`, `board`, `subjects`, `language`, `role` | the student (own learning fields); role only via allowlist trigger |
| `subscriptions` | `user_id`, `plan_id`, `platform` (`play`/`promo`/`manual`), `is_active`, `expires_at`, `purchase_token`, `play_verified_at` | `verify-purchase` function, `admin_set_subscription` |
| `promo_codes` | `sha256` pk, `code`, `note`, `created_by`, `redeemed_by/at` | `admin_promo_create` / `admin_promo_revoke` (console), `redeem_promo()` (student) |
| `app_config` | the single runtime-config row | `admin-config` Edge Function |
| `ai_usage` | per-call ledger: `user_id`, `kind` (`scan`/`doubt`), `day`, `tokens_prompt`, `tokens_output` | `teacher-ai` function |
| `study_pages` | saved pages per user | the app |
| `admin_emails` | allowlist that grants `role = admin` on sign-up | dashboard only |
| `admin_audit_log` | `id`, `actor` + `actor_email`, `action` (`premium.grant`, `premium.revoke`, `promo.create`, `promo.revoke`), `target_user_id`, `target_name`, `detail`, `created_at` | only the definer RPCs below (RLS on, no policies, no client grants — read it through `admin_audit_list`) |

RPCs (`0003_admin_console.sql` + `0020_admin_console_v2.sql`, all
`security definer`, `search_path` pinned to `public`, all start with
`if not is_admin() then raise 'not_admin'`, all `revoke … from public, anon` and
`grant execute … to authenticated` only). **Shipped** = on the server in the
migration named in the last column; before 0020 the console hid these sections
on `AdminConsoleException.unavailable`.

| RPC | In | Out | Shipped |
|---|---|---|---|
| `admin_dashboard()` | — | jsonb: users_total, users_new_7d, premium_total, promo_total, pages_total, scans_today, doubts_today, tokens_today, tokens_7d, active_users_7d | ✅ 0003 |
| `admin_users_page(p_query, p_limit, p_offset, p_sort)` | search (name / email / class / id prefix), page, sort `newest` \| `ai30d` \| `name` | id, display_name, **email** (from `auth.users`), **role**, class_level, **board**, language, created_at, is_premium, plan_id, plan_platform, expires_at, pages_count, scans_30d, doubts_30d, tokens_30d, last_active | ✅ 0020 (v2; `p_sort` defaults, so the 3-argument call still resolves) |
| `admin_list_subscriptions(p_only_active, p_limit)` | filter | user_id, display_name, plan_id, platform, is_active, still_valid, expires_at, updated_at, has_purchase_token | ✅ 0003 |
| `admin_usage_daily(p_days)` | 1–180 | day, scans, doubts, tokens_prompt, tokens_output, users | ✅ 0003 |
| `admin_usage_top_users(p_days, p_limit)` | | user_id, display_name, **email**, **class_level**, is_premium, scans, doubts, tokens | ✅ 0020 (v2) |
| `admin_recent_activity(p_limit)` | default 20 | user_id, display_name, email, kind (`scan` \| `doubt` \| `signup`), subject (`''` — `ai_usage` records none yet), pages_count, tokens, is_premium, created_at — newest first | ✅ 0020 |
| `admin_promo_list(p_limit)` | default 50 | sha256, code (clear text — admin only), note, created_by, created_at, redeemed_by, redeemed_by_name, redeemed_at | ✅ 0020 |
| `admin_promo_create(p_codes, p_note)` | `text[]` of clear codes | — (hashed with pgcrypto `digest(…,'sha256')`; duplicates ignored, one `promo.create` audit row) | ✅ 0020 |
| `admin_promo_revoke(p_sha256)` | | — (deletes; one `promo.revoke` audit row) | ✅ 0020 |
| `admin_audit_list(p_limit)` | default 30 | id, actor (email, else uuid), action, target_user_id, target_name, detail, created_at — newest first | ✅ 0020 |
| `admin_ping()` | — | jsonb: `server_time` | ✅ 0020 |
| `admin_server_info()` | — | jsonb: `server_time`, `latest_migration_version`, `latest_migration_name`, `migrations_applied`, `postgres_major`, `console_bundle` — the newest row of `supabase_migrations.schema_migrations` (null / 0 when the project tracks none). The Server tab's "database up to date?" check: the RPC answering proves 0021 is applied; `latest_migration_name` ≠ `admin_server_info` means the database is ahead of the build | ✅ 0021 (applied live 2026-12-01) |
| `admin_set_subscription(p_user, p_active, p_expires_at)` | | — (also appends a `premium.grant` / `premium.revoke` audit row whose `detail` carries `active=` and `expires_at=`) | ✅ 0002, audited in 0020 |
| `is_admin()` | — | boolean (the gate's check) | ✅ 0002 |

Nothing in §6 is missing on the server any more: with 0020 applied,
`AdminConsoleException.unavailable` only fires when a project has not run the
migration. The RPCs are covered off-line by
`supabase/tests/admin_console_v2_fixture.sql` +
`PGLITE_MODULE=… node tool/test_admin_console_v2.mjs` (anon denied, non-admin
`42501`, admin rows, sort, id-prefix search, promo round trip, audit, ping).

## 6. Client service interface (what screens may call)

`TeacherScope.of(context).admin` → `AdminService` (`lib/services/admin_service.dart`):

* `isUnlocked`, `adminIdentity`, `hasServerSession`, `isDemo`, `settings`,
  `lastSyncError`, `supabaseConfigured`
* `AdminConsoleService? console()` — `null` without a server session **unless**
  the preview is on; screens render `AdminNeedsSession` on `null`.
* `saveSettings(RemoteAppSettings)` → local + `admin-config` (skipped in preview)
* `enableDemoMode()`, `lock()`, `verifyDevAccess`, `verifyRemoteAccess`,
  `attachSession`; statics `demoBuild`, `demoAvailable`, `webDemoRequested()`.

`AdminConsoleService` (`lib/services/admin_console_service.dart`), all
`Future`s, all throw `AdminConsoleException` (`notAdmin` / `unavailable`):

```dart
Future<AdminDashboardStats>      dashboard();
Future<List<AdminUserRow>>       users({String query = '', int limit = 100, int offset = 0, String sort = AdminUserSort.newest});
Future<List<AdminSubscriptionRow>> subscriptions({bool onlyActive = false, int limit = 200});
Future<List<AdminUsageDay>>      usageDaily({int days = 14});
Future<List<AdminUsageUser>>     usageTopUsers({int days = 7, int limit = 10});
Future<List<AdminActivityRow>>   recentActivity({int limit = 20});     // needs bundle D
Future<List<AdminPromoCodeRow>>  promoCodes({int limit = 50});         // needs bundle D
Future<void>                     createPromoCodes({required List<String> codes, String note = ''});
Future<void>                     revokePromoCode({required String sha256});
Future<List<AdminAuditRow>>      auditLog({int limit = 30});           // needs bundle D
Future<DateTime>                 ping();  int? lastPingMillis;         // needs bundle D
Future<AdminServerInfo>          serverInfo();                            // needs 0021 (unavailable until then)
Future<void>                     setSubscription({required String userId, required bool active, DateTime? expiresAt});
```

Models: `AdminUserRow` (`id`, `studentId`, `displayName`, `email`, `role`,
`classLevel`, `board`, `isPremium`, `planId`, `planPlatform`, `expiresAt`,
`pagesCount`, `scans30d`, `doubts30d`, `aiCalls30d`, `tokens30d`, `lastActive`,
`createdAt`, `label`), `AdminSubscriptionRow`, `AdminUsageDay`, `AdminUsageUser`,
`AdminActivityRow`, `AdminPromoCodeRow`, `AdminAuditRow`, `AdminDashboardStats`,
`AdminServerInfo` (`serverTime`, `latestMigrationVersion`,
`latestMigrationName`, `migrationsApplied`, `postgresMajor`, `consoleBundle`,
`isInStep`, `isAhead`).
`AdminConsoleService.requiredMigrationName` / `requiredMigrationFile` /
`consoleV2MigrationFile` name the migrations the Server tab tells the owner to
apply when `serverInfo()` / `ping()` answer `unavailable`.
`AdminUserSort.values` = `newest`, `ai30d`, `name`.

Preview: `AdminDemoConsole` (12 sample students, deterministic usage, 5 promo
codes, activity feed, audit log) in `lib/services/admin_demo_data.dart`.

## 7. Tests

| File | Covers |
|---|---|
| `test/admin_test.dart` | gate denial, promo generator, `is_admin` round-trip, settings cache |
| `test/admin_console_test.dart` | RPC client: payloads, headers, `not_admin`, session requirement |
| `test/admin_demo_mode_test.dart` | preview console (search by id prefix, grant/revoke, promos, feed, audit, `serverInfo()` in step), `AdminService` preview mode makes zero network calls, `p_sort` only when non-default, PGRST202 → `unavailable`, Students/Plans/Usage tabs render on sample data with the id chip, gate preview button, root-route lock |
| `test/admin_users_screen_test.dart` | Students: id chip per row, filters, sort param, load-more, sheet; bulk selection (long-press / Select icon, All loaded / None / Done, confirm dialog with id chips, sequential grant/revoke + snackbar, 360 px / 1.3×) |
| `test/admin_plans_usage_test.dart` | Plans: id + platform chips, Expired state, Extend, CSV export, expiry presets; Usage: id chips, drill-down sheet with the student profile, CSV export, 7–90-day ranges, 360 px / 1.3× |
| `test/admin_overview_test.dart` | Overview dashboard cards, chart, activity feed (and its `unavailable` fallback), Promos list/create/revoke, Server ping |
| `test/admin_audit_test.dart` | tab order (Audit 7, Server 8), audit rows (action chip + name + id chip), filter and limit chips (limit reaches `auditLog(limit:)`), schema card: in step / 0021 missing / 0020 missing, retry |

## 8. Gaps (the backlog the next batch draws from)

Status after batch 2 (`main` @ `600a5be`: prerequisite `af164ff`, D
`e6ceb8c`, B `ad8f4b1`, C `d87ab4e`, A `294b677`, Captain fixes `600a5be`):

1. ~~Overview shows device numbers, not the server dashboard; no trend, no feed.~~
   **Done (C, batch 1)** — `admin_dashboard` cards, 7-day chart, recent activity.
2. ~~Students: no filters, no sort, no pagination, no custom expiry, no role
   badge.~~ **Done (A, batch 1).** ~~Bulk selection.~~ **Done (A, batch 2).**
   Open: a per-student history (grants / revokes for one id) needs an audit
   filter by target — see 10.
3. ~~Plans / Usage: no id chips, no export, no per-student drill-down.~~
   **Done (B, batch 1).** ~~Date-range presets on Plans; per-student page from
   Usage.~~ **Done (B, batch 2)** — expiry presets + the student's profile in
   the drill-down. Open: a cost estimate per student (needs spend data from the
   Hub — not a console gap until the Hub reports it).
4. ~~Promos: codes not stored, no redeemed-by, no revoke.~~ **Done (C + D,
   batch 1)** — `0020` applied on the live project on 2026-12-01
   (`20261201093048 admin_console_v2`).
5. ~~No audit trail.~~ **Done (D, batch 1).** ~~Audit tab.~~ **Done (C, batch
   2).** Config saves: the updated `admin-config` function writes a
   `config.update` row with the changed keys — function **deployed
   2026-12-01 (v10)**.
6. ~~Server tab static; no ping.~~ **Done (C, batch 1).** ~~"Latest migration
   applied" check.~~ **Done (C + D, batch 2)** — the Server tab reports
   *0021 missing* until `0021_admin_server_info.sql` is applied live —
   **applied live 2026-12-01**.
7. Bangla: the console is English-only (acceptable for a single owner; noted).
8. ~~Server RPCs do not exist yet~~ — `0020` live since 2026-12-01; `0021` is
   applied live on 2026-12-01 (`20261201105622 admin_server_info`, 18
   migrations).
9. Promo redemption from the student side still goes through the paywall kit's
   hash list; a student-side "enter code" flow against `promo_codes` is a
   product decision, not a console gap.
10. Open for a batch 3: Audit export / filter by student (see 2); "last saved
    by / at" on App config (`app_config.updated_by / updated_at` are written,
    not shown); Deepa's real-time grounding (date injection + search caching in
    the `teacher-ai` function) — a separate plan, not a console gap.

## 9. Checking a change here

* `python3 tool/preflight.py` — always.
* `flutter test test/<file>_test.dart` — the one file that covers the edit.
* Widget tests build the console on the **preview** scope
  (`services.admin.enableDemoMode()`), so they need no server; see
  `test/admin_demo_mode_test.dart` for the harness.
* Shared surfaces (`admin_console_service.dart`, `admin_console_widgets.dart`,
  `admin_service.dart`, `admin_home_screen.dart` tab list, `shot_registry.dart`)
  → `flutter analyze` + the three admin test files.
* Look at it: `python3 tool/local_screenshots.py --shot admin_students` after
  any Students change (add a shot if you add a tab).

## 10. Worker plan — batch 1 (4 workers, file-disjoint)

> **Shipped.** A `567e73d` (Students), B `3e391c7` (Plans/Usage),
> C `be8ddb2` (Overview/Promos/Server), D `c49c711` (SQL v2 + pglite tests),
> Captain glue `68c9a83` / `787b1c5` (format). CI run #39 on `787b1c5`.
> Kept below as the record of what each bundle was asked to deliver; §8 lists
> what is still open for a batch 2.

All four pull `main` after the Captain's prerequisite push (preview mode,
models with `studentId`/`email`/`role`, `AdminStudentIdChip`,
`AdminDemoBanner`, service methods, shots). Every screen must work **both** on
the preview console and on a real server (new RPCs may be missing → hide the
section, never crash). Shared files (`admin_console_widgets.dart`,
`admin_console_service.dart`, `admin_service.dart`, `shot_registry.dart`) are
**read-only** for workers: keep new widgets private to your screen file.

### Worker A — Students tab

*Owned:* `lib/screens/admin/admin_users_screen.dart`,
`test/admin_users_screen_test.dart` (new).
*Build:* filter chips All / Premium / Free / New 7d; sort menu Newest / Most AI
(30d) / Name (uses `users(sort:)`); "Load more" with `offset` (page size 50);
sheet gains email, role badge (`admin`/`student`), board, custom expiry
(days picker 7/30/90/365 + date), *Copy id* and *Copy email*; row shows
`AdminStudentIdChip` + email line (already there — keep). Every list row:
name + id together.
*Check:* `flutter test test/admin_users_screen_test.dart` — preview scope,
asserts id chip per row, filter counts, load-more appends, sort param.
*Commit:* `feat(admin): students tab — filters, sort, load-more, richer sheet`

### Worker B — Plans & Usage tabs

*Owned:* `lib/screens/admin/admin_subscriptions_screen.dart`,
`lib/screens/admin/admin_usage_screen.dart`, `test/admin_plans_usage_test.dart`
(new).
*Build:* Plans: `AdminStudentIdChip` + email on rows, platform chips
Play/Promo/Manual, *Expired* state, *Export CSV* (copy + share via
`smart_share_card`? no — Clipboard + `SelectableText` dialog is enough), extend
expiry action. Usage: `AdminStudentIdChip` on heaviest-user rows, tap → student
sheet (reuse the row data; no cross-screen navigation), *Export CSV* for daily
and top users, per-student drill-down summary. Keep range chips.
*Check:* `flutter test test/admin_plans_usage_test.dart`.
*Commit:* `feat(admin): plans & usage — ids on rows, filters, CSV export`

### Worker C — Overview, Promos, Server tabs

*Owned:* `lib/screens/admin/admin_home_screen.dart`,
`test/admin_overview_test.dart` (new). (Tabs 0, 6, 7 only; leave `_KeysTab`
and `_ConfigTab` as they are except for shared clean-ups.)
*Build:* Overview → `dashboard()` stat cards (Students, New 7d, Premium share,
Pages, Scans/Doubts today, Tokens today/7d, Active 7d), 7-day `AdminBarChart`
from `usageDaily(7)`, "Recent activity" from `recentActivity()` (hide section
on `unavailable`), keep device cards as a secondary row. Promos → list from
`promoCodes()` (code hint, note, created, redeemed by **name + id**), generate →
`createPromoCodes()` then show codes once, *Revoke* per code. Server → `ping()`
row "Supabase reachable · 123 ms" with retry, rest unchanged. In preview all of
this works out of the box.
*Check:* `flutter test test/admin_overview_test.dart`.
*Commit:* `feat(admin): overview dashboard, promo list & server ping`

### Worker D — Backend: SQL RPCs + Node tests

*Owned:* `supabase/migrations/0020_admin_console_v2.sql` (new),
`supabase/tests/admin_console_v2_fixture.sql` (new, if needed),
`tool/test_admin_console_v2.mjs` (new, pglite pattern of
`tool/test_profile_security.mjs`), `docs/ADMIN_CONSOLE.md` §5 table update.
*Build:* `admin_users_page` v2 (add `email` from `auth.users`, `role`, `board`,
optional `p_sort` newest/ai30d/name, id-prefix search, keep the 3-arg overload
working), `admin_usage_top_users` v2 (+ `email`, `class_level`),
`admin_recent_activity(p_limit)`, `admin_promo_list(p_limit)`,
`admin_promo_create(p_codes text[], p_note)`, `admin_promo_revoke(p_sha256)`,
`admin_audit_log` table + `admin_set_subscription` writes to it +
`admin_audit_list(p_limit)`, `admin_ping()` → `jsonb {server_time}`. Every
function `security definer`, `is_admin()` guard, `revoke … from public, anon`,
`grant execute … to authenticated`. Return column names exactly as in §6.
*Check:* `PGLITE_MODULE=… node tool/test_admin_console_v2.mjs` — anon/authenticated
denied, admin allowed, sort/search/id-prefix, promo create/list/revoke, audit
rows written.
*Commit:* `feat(admin): console v2 RPCs — activity, promos, audit, ping, sort`

## 11. Worker plan — batch 2 (4 workers, file-disjoint)

> **Shipped.** Prerequisite `af164ff` (Captain: `serverInfo()` + model +
> demo + tests). D `e6ceb8c` (`0021_admin_server_info.sql`, pglite 20/20,
> `admin-config` audit row), B `ad8f4b1` (Plans expiry presets, Usage
> profile in drill-down, 90 d), C `d87ab4e` (Audit tab at index 7, Server
> schema card at 8, shots `admin_audit` / `admin_server`), A `294b677`
> (bulk select / grant 30 d / revoke). Captain fixes `600a5be`:
> `_reload()` handed a Future to `setState()`; the bulk confirm dialog put a
> `ListView` inside `AlertDialog`'s `IntrinsicWidth`; 90 bars overflowed the
> chart's fixed gap and labels — the chart now has a dense mode and a label
> row; bulk-run tests pump through the sequential demo writes before
> settling. Verified: analyze clean · preflight 0 · `flutter test` 361/361 ·
> pglite 20/20 + 10/10 · shots viewed.
>
> **Live, 2026-12-01 (owner approved):** `0021_admin_server_info.sql`
> applied as `20261201105622 admin_server_info` (definer, `search_path`
> pinned, anon ✗ / authenticated ✓, ledger 18 rows, Postgres 17); the updated
> `admin-config` function deployed (v10, `verify_jwt` on; the live body had
> matched the repo at v9, so nothing was overwritten).

| Worker | Owned | Delivered |
|---|---|---|
| A | `admin_users_screen.dart`, its test | long-press / *Select* icon → checkboxes, *N selected · All loaded / None · Done*, bottom bar, confirm dialog with id chips, sequential writes + progress, failure dialog |
| B | `admin_subscriptions_screen.dart`, `admin_usage_screen.dart`, their test | expiry presets (client-side, `applyPlanPreset`), filtered CSV; drill-down pulls `users(query: id)`; 90-day range |
| C | `admin_home_screen.dart`, `admin_audit_screen.dart`, `admin_audit_test.dart`, `admin_overview_test.dart`, `shot_registry.dart` | Audit tab, schema card with ping fallback, two shots |
| D | `0021_admin_server_info.sql`, fixture, `test_admin_console_v2.mjs`, `admin-config/index.ts`, §4–§5 rows | `admin_server_info()`, ledger-less fallback test, `config.update` audit + `{ok, changed}` response |

## 12. Batch 3 — Deepa real-time grounding (shipped 2026-12-01)

> **Why.** Deepa had no clock and no news: "আজ কত তারিখ?" and "মাধ্যমিক
> ২০২৭ পরীক্ষার রুটিন কবে প্রকাশ হয়েছে?" were answered from the model's
> stale memory. Option A was chosen — server date line + the owner's exam
> calendar + keyword-triggered Google News RSS grounding for time-sensitive
> *doubts* only, 12 h `ai_search_cache`, no API key, no Hub change (the Hub
> payload fields are fixed, so Gemini's own grounding stayed out).

**Chain.** `0504f19` → D `a2b9664` → C `6ebf80b` → Captain `12ddb09`
(`grounding.ts` + `grounding_test.ts` only: `কাল` needs letter lookarounds —
the bare substring fired on "কালো বস্তু"; bare English `result` / `current` /
`date` triggers dropped — "electric current", "the result is 42" are chapter
words, not time questions; `deno fmt --single-quote`). CI #42 green.

| Worker | Owned | Delivered |
|---|---|---|
| D | `0022_realtime_grounding.sql`, `teacher-ai/grounding.ts` + `grounding_test.ts`, `handler.ts`, `index.ts`, `admin-config/index.ts`, `tool/test_realtime_grounding.mjs`, `tool/bundle_teacher_ai.py` | 3 `app_config` columns + `ai_search_cache` (RLS, no client grants, 12 h); pure classifier / RSS parser / prompt blocks (22 Deno tests); grounding block in the handler after `reserve`, before the Hub, replay hash from the ORIGINAL payload; 5-min settings cache, 20/min limiter, 6 s budget; bundle builder |
| C | `remote_settings.dart`, `_ConfigTab` in `admin_home_screen.dart`, `test/admin_test.dart`, `test/admin_overview_test.dart`, §4 sentence | "Real-time answers (Deepa)" section — live-news switch + bn/en exam-calendar fields, 3-key round trip + defaults, no overflow at 360 px / 1.3× |

**Live, 2026-12-01 (owner approved — "sob kichur permission dilam tomake").**
`0022_realtime_grounding.sql` applied as `20261201113312 realtime_grounding`
(`realtime_search_enabled` bool default true, `board_calendar_bn` / `_en`
text default '' on the existing row; `ai_search_cache` RLS on, 0 policies,
grants = postgres + service_role only, pkey + `fetched_at desc` index).
`admin-config` redeployed **v11** (`verify_jwt` true, three new `ALLOWED_KEYS`).
`teacher-ai` redeployed **v8** from `build/teacher-ai-bundle.ts` (40,643 B,
`deno check` ✓, byte-identical to the repo sources) with `verify_jwt` read
first and left **false** as it was. Probe: `POST {}` → 401 `invalid_token`
in 0.07 s on both functions (handler up, JWT check intact).

**Not touched.** `ai_teacher_service.dart` — clients ignore the extra
`grounded: true` / `sources: n` keys on a grounded answer; the Hub payload
shape is unchanged, so the Hub needs no deploy.

**Hotfix, same day — v8 never served.** The first test from the app still
answered "২২ মে, ২০২৪": `teacher_ai_requests` had the row (`grounded` null),
`ai_search_cache` stayed empty, and a decoy system message ("today is 7 March
2031") reached the model while the function's own date line did not — so the
grounding block was not running at all, although the v8 body was stored. A
temporary probe function proved the runtime fine (`Intl` + Asia/Kolkata works,
Google News RSS answers 200 with 60 items in ~0.5 s) and that updates go live
in seconds; the stored v8 body simply never took effect. `teacher-ai` **v9**
(same grounding logic) went live immediately and answered "১লা ডিসেম্বর, ২০২৬,
মঙ্গলবার" with `date+news:6`. What v9 adds so this can never hide again:
`x-teacher-ai-build: <sha7>-<utc>` on every response (OPTIONS included) —
**check it after every deploy**; `x-teacher-ai-grounding: date | date+calendar
| …+news:N | …+news:none | …+news:error | error:<why>` — one curl tells which
step ran; `formatToday` has an Intl-free twin (`formatTodayManual`, tested
equal to the Intl path for every hour of 2026–27) as a fallback; every
swallowed grounding error is `console.error`-ed; `bundle_teacher_ai.py`
hoists `npm:` imports to the top and stamps the build id. v11: the
`ai_search_cache` upsert is handed to `EdgeRuntime.waitUntil` — a floating
promise is dropped when the isolate freezes at the end of the response, so
v9/v10 never wrote a cache row — but that was not the cause either (see below).
Guest verification: date question ✓, routine question → "১৫ ফেব্রুয়ারি, ২০২৭"
with an ABP Ananda source ✓.

**Root cause (temporary probe, 12:25 UTC; probe deleted afterwards).** `service_role`
has **no default table privileges in this project**. Every table an Edge Function
touches with the service key needs an explicit grant — only `admin_audit_log`,
`play_purchase_claims` and `teacher_ai_requests` had one. 0022 revoked the client
grants on `ai_search_cache` and never granted the service role, so the upsert
failed with `permission denied`, the error was swallowed and the table stayed
empty. The same default had been assumed for `app_config`: `loadGroundSettings`
fell back to "search on, no calendar" on every request, and `admin-config`'s
console save could only answer `write_failed`. Migration
`0023_service_role_grants` grants `select, insert, update` on both tables to
`service_role` only (anon/authenticated get nothing). The grounding header now
ends in `:cached` when the news came from `ai_search_cache`, so one curl proves
the cache works. Tests: 25/25 Deno.

**To see it work (owner).** In the app ask Deepa "আজ কত তারিখ?" (correct
date, every action) and "মাধ্যমিক ২০২৭ পরীক্ষার রুটিন কবে প্রকাশ হয়েছে?"
(doubt → news lookup → answer ends with a "সূত্র / Sources" list; if Google
News is unreachable from the function's region the answer is ungrounded but
still correct about the date). Paste the published routine in *App config →
Real-time answers (Deepa) → Exam calendar* (bn/en) to make exam dates
authoritative without a search. Admin UI: *App config* tab, between the AI
switches and the premium switches.

## 13. Batch 4 — Play verification grant + the owner's view of Deepa (shipped 2026-12-01)

**Why.** The `service_role` default-privilege gap (§12 root cause) was wider
than `ai_search_cache`: `subscriptions` had no grant either, so
`verify-purchase/service.ts` died on its first lookup and every Play purchase
answered `verification_storage_unavailable` before Google Play was asked; a
student could pay and never get Pro. And the owner had no way to see whether
grounding worked for students (there are no function logs).

**Chain.** Captain `35535d6` (interface: `AdminAiRequest` model,
`AdminConsoleService.recentAiRequests()`, Server tab expects `0025`, demo rows)
→ D `7e5fd4d` (`0024_subscriptions_service_grant`, `0025_admin_recent_ai_requests`,
`SETTINGS_TTL_MS` 5 min → 60 s, `tool/test_service_role_grants.mjs`) → C
`dbeb487` (Config tab: *Recent Deepa answers* + save-propagation hint, §4
sentence, `test/admin_config_tab_test.dart`) → Captain `dd0485a` (format),
`9cec348` (test assertion fix). CI #48 green: 373/373 Flutter.

**Live.** Migrations `20261201153555 subscriptions_service_grant` and
`20261201153600 admin_recent_ai_requests`;
`has_table_privilege('service_role','public.subscriptions','select'|'update')` = true,
anon = false. RPC called live with an admin claim → 20 rows (grounded ✓, sources
6, latency 7.5 s, 0 failed); without it → `42501 not_admin`. `teacher-ai` v13
(build `9cec348-20261201T1546Z`, verify_jwt false): date question →
`date+news:6:cached`, grounded true.

**What the owner sees.** *App config* tab, below the calendar fields: **Recent
Deepa answers** — newest 20, local time, student (name + id chip), action,
`failed` in coral, `✓ grounded · N sources` in mint or `plain`, `· 6.1 s`;
Refresh icon reloads. Under *Save configuration*: "Deepa picks up a save within
about a minute." (the function caches `app_config` for 60 s). Before 0025 the
list says so in one muted line and the rest of the tab keeps working.

**Regression guard.** `tool/test_service_role_grants.mjs` (pglite, 8 checks)
scans every Edge Function source that uses `SUPABASE_SERVICE_ROLE_KEY`, collects
each `.from('<table>')` and asserts `has_table_privilege('service_role', …,
'select')` — the next function that touches a table without a grant fails here,
not in production. Rule for every future migration: **grant to `service_role`
explicitly; this project has no defaults.**

**Not done here.** A real Play test purchase (needs a Play tester account);
`explain` function untouched (anon client, not affected).

## 14. Batch 5 — Deepa's sources stay honest + Hub web search (2026-12-01)

**Why.** The live v13 check exposed two things. (1) For a date-only question
Deepa "cited" `রিয়েল-টাইম সিস্টেম ক্যালেন্ডার` — a source of its own invention — and
for a routine question it wrote `【https://www.bd-pratidin.com/…/1234567】`; the
RSS path of §12 could only say "not yet announced" for a routine that had been
published. (2) The AI Key Hub (`ai-key-hub`, Keshab's own key pool) can run a
live lookup inside the model call — Gemini's native Google Search grounding —
which is both more current and free of keys on our side.

**Chain.** Captain `5790550` (`0026 hub_web_search_enabled` default on;
`admin-config` ALLOWED_KEYS += the key; `teacher-ai` `web_search` branch,
`source_links`, `sourceRule()` on every prompt) → first live check (v14) failed:
the Hub's Google keys were rate-limited, so the Hub fell to a non-Google key plus
its scraped Bing/DuckDuckGo search — 26 s then **502**, or groq with
`web_search:true`, **0 sources and a made-up link** → Captain `50c0903`: Google
pinned, the searched call is one JSON request delivered whole, a failed lookup
falls back to the plain call, invented citations are stripped, `grounded` needs
≥ 1 link. Live: `admin-config` v12 (verify_jwt true), `teacher-ai` v15 (build
`50c0903-20261201T1611Z`, verify_jwt false), migration `20261201155936
hub_web_search`.

**How the Hub routes `web_search`.** Google keys first; native Google Search
grounding only when the first candidate is Google *and* no non-Google key sits in
the failover set (otherwise it prepends its own scraped search: slow, no usable
sources). So `teacher-ai` sends `provider: 'google'` with the lookup: either
Gemini with grounding, or a fast failure → the plain call answers instead of a
502 (header `…+web:hub:fallback`). The searched attempt is capped at 45 s; the
plain call keeps the 90 s cap.

**Header contract (v15).** `x-teacher-ai-grounding` = `date` | `date+calendar` |
`…+news:N[:cached]` | `…+news:none|error` | **`…+web:hub:N`** (N source links) |
**`…+web:hub:none`** (searched, no link → not grounded) |
**`…+web:hub:fallback`** (lookup failed: non-2xx, empty text, > 45 s; answered
without it). A searched answer is one JSON call to the Hub, so even streaming
clients get it whole — `meta`, one `delta`, `done` — and the header carries the
count. Answer JSON: `grounded: true` only with ≥ 1 link, `sources`,
`source_links[{title,url}]` (http(s) only, ≤ 10; the Hub's are
`vertexaisearch.cloud.google.com/grounding-api-redirect/…`).

**Live evidence (v15, fresh guests, 16:15Z).** Routine question → 200 in 8.0 s,
`date+web:hub:9`, google / gemini-2.5-flash, 9 links, the 2–16 March 2027
proposal with the earlier 15–25 Feb schedule and the census caveat; date
question → 4.0 s, `…+web:hub:7`; the same question with `stream:true` → SSE,
`…+web:hub:7`, exactly 3 events, `grounded: true`, no URL inside the text.

**Sources rule, two halves.** Prompt half: `sourceRule()` rides every prompt
(date stage included) — only given links, never a URL / `【…】` / `[n]` of its
own, no list when nothing was used. Deterministic half: `stripInventedCitations()`
runs on every JSON answer and on the `done` text — URLs, `【…】` markers and
markdown links that were not handed over are removed (given = the RSS items or the
Hub's own links); when nothing was given, `[n]` markers and a trailing
`সূত্র / Sources` block go too. URLs already in the conversation and the official
board sites may stay. Streamed deltas cannot be recalled; the app displays the
`done` text.

**Owner switch.** `app_config.hub_web_search_enabled` (default on) through
`admin-config`; the Config tab gets the toggle with worker C (Batch 5 / item 5).
Off = the RSS path of §12. A failed settings read keeps the RSS path
(`hubWebSearch=false`), never a 5xx.

**Not done here.** Showing `source_links` in the student app; the Hub-side
question of why its Google keys were rate-limited at 16:00Z (Keshab's Hub
dashboard); a real Play test purchase.
