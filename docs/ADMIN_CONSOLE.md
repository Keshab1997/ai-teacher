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

*Today:* `_StatCard`s from the **device** — saved pages, scans/doubts today,
plan, AI Key Hub status — plus a "central provider routing" note. It does not
yet show the server dashboard although `admin_dashboard()` exists (Usage uses
it). *Gaps:* no student count, no premium share, no trend, no activity feed.

### Students (tab 1) — `admin_users_page` + `admin_set_subscription`

Search box (400 ms debounce, matches name / class / id prefix / email), result
count + premium count chips, `RefreshIndicator`, infinite-ready list.
Row = avatar initial, name, `AdminStudentIdChip`, `PRO`, subtitle with email,
class, pages, AI calls, tokens, joined date. Tap → sheet: name, full id, plan /
platform / pages / calls / tokens chips, plan end, last activity, **Grant 30
days**, **Grant 1 year**, **Revoke premium**, **Copy student id**.
*Gaps:* no filters (free/premium/new), no sort, no "load more" (the service
already accepts `offset`), no email/role in the sheet, no custom expiry.

### Plans (tab 2) — `admin_list_subscriptions` + `admin_set_subscription`

ChoiceChips *Active* / *All history*, mini-stats *Valid now*, *Rows shown*,
*From Play*, "Mix by plan" breakdown, rows with plan id, platform, expiry,
`ACTIVE` chip, *Play token* chip. Swipe/tap → **Revoke** with a confirm dialog
that warns the Play purchase is not cancelled. *Gaps:* no id chip on rows, no
platform filter, no export.

### Usage (tab 3) — `admin_dashboard` + `admin_usage_daily` + `admin_usage_top_users`

Range chips 7/14/30 days; stats *Students*, *Premium*, *Active 7d*, *Tokens 7d*,
*Scans today*, *Pages saved*; `AdminBarChart` of scans vs doubts; "Heaviest
users" top-10 with `PRO` chips; a "How this is measured" note. *Gaps:* no id
chip on the top-user rows, no tap-through to the student, no CSV export, no
cost estimate.

### API keys (tab 4)

Status banner for the AI proxy, a tile that opens the **AI Key Hub dashboard**
(`AppConfig.aiHubDashboardUrl`), and the rule that provider keys never live in
this app (`docs/AI_KEY_HUB_SETUP.md`). Read-only by design.

### App config (tab 5) — Edge Function `admin-config` → `app_config`

Form for the one `app_config` row: welcome video URL, notice banner (en/bn),
free scans/doubts per day, maintenance mode, AI enabled + off-message (en/bn),
premium tab enabled, paywall buttons, home title/tagline (en/bn), login
title/subtitle (en/bn), guest login. **Save configuration** writes locally,
then `POST /functions/v1/admin-config` with the admin JWT
(`ALLOWED_KEYS` in the function must list every column — a column missing there
is silently dropped), then `remoteConfig.adopt(...)` so the device updates
immediately. *Gaps:* no "last saved by/at" display. Saves write a `config.update` audit
row carrying the changed keys (visible in the Audit tab) once the updated
function is deployed.

### Promos (tab 6) — local generator (+ `promo_codes` table on the server)

Pick 1/5/10/25 → **Generate** `AIT-XXXX-XXXX` codes; list code + SHA-256;
**Copy code,hash list**. Codes are shown once; the hashes go into
`SmartPaywallController(validPromoSha256Hashes:)` or the `promo_codes` table
(`0002_admin.sql`, RLS "admin manages promos"). *Gaps:* nothing is stored from
the app — no list of existing codes, no redeemed-by, no revoke.

### Server (tab 7)

Four status rows — AI Key Hub, Supabase, Server-gated AI, Play Billing products
— each with an icon, a sentence, and the exact missing step. Static text today.
*Gaps:* no live ping, no function/migration version.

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
| `admin_server_info()` | — | jsonb: `server_time`, `latest_migration_version`, `latest_migration_name`, `migrations_applied`, `postgres_major`, `console_bundle` — the newest row of `supabase_migrations.schema_migrations` (null / 0 when the project tracks none). The Server tab's "database up to date?" check: the RPC answering proves 0021 is applied; `latest_migration_name` ≠ `admin_server_info` means the database is ahead of the build | ✅ file ready (0021) — live apply pending |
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
| `test/admin_demo_mode_test.dart` | preview console (search by id prefix, grant/revoke, promos, feed), `AdminService` preview mode makes zero network calls, `p_sort` only when non-default, PGRST202 → `unavailable`, Students/Plans/Usage tabs render on sample data with the id chip, gate preview button, root-route lock |

## 8. Gaps (the backlog the next batch draws from)

Status after batch 1 (`main` @ `787b1c5`: preview + models, A Students, B
Plans/Usage, C Overview/Promos/Server, D SQL v2):

1. ~~Overview shows device numbers, not the server dashboard; no trend, no feed.~~
   **Done (C)** — `admin_dashboard` cards, 7-day chart, recent activity.
2. ~~Students: no filter chips, no sort, no pagination UI, no custom expiry, no
   role badge.~~ **Done (A)** — still open: bulk selection.
3. ~~Plans / Usage: no id chips, no export (CSV), no per-student drill-down.~~
   **Done (B)** — still open: date-range presets on Plans, per-student page from
   Usage (today the sheet shows the row's data only).
4. ~~Promos: generated codes are not stored or listed; no redeemed-by; no revoke.~~
   **Done (C + D)** — needs migration `0020` applied on the live project.
5. ~~No audit trail of admin actions.~~ **Done (D)** — `admin_audit_log` is
   written; **open**: an *Audit* tab that lists it (`console.auditLog()` is
   ready, no UI yet) and config saves are not audited.
6. ~~Server tab is static text; no ping.~~ **Done (C)** — still open: "latest
   migration applied" check.
7. Bangla: the console is English-only (acceptable for a single owner; noted).
8. ~~Server RPCs do not exist yet~~ **Shipped in `0020_admin_console_v2.sql`** —
   apply it to the live project (Supabase dashboard → SQL editor, or the
   Arena Supabase connection's `create_migration`) before expecting the
   Overview feed / Promos list / ping to answer with real data.
9. Promo redemption from the student side still goes through the paywall kit's
   hash list; a student-side "enter code" flow against `promo_codes` is a
   product decision, not a console gap.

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
