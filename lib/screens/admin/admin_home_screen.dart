import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_config.dart';
import '../../models/remote_settings.dart';
import '../../services/admin_console_service.dart';
import '../../services/admin_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_audit_screen.dart';
import 'admin_console_widgets.dart';
import 'admin_subscriptions_screen.dart';
import 'admin_usage_screen.dart';
import 'admin_users_screen.dart';

/// The admin console: everything Keshab needs in one place.
///
/// * **Overview** — live counters and AI Key Hub setup status.
/// * **Students** — every profile with plan + AI usage, manual grant/revoke.
/// * **Plans** — active/historical subscriptions, one-tap revoke.
/// * **Usage** — server-side AI ledger: daily chart, tokens, heaviest users.
/// * **API keys** — manage provider keys in the central AI Key Hub dashboard.
/// * **App config** — welcome video, notice banner, free-tier meters,
///   maintenance mode (saved locally, pushed to Supabase when configured).
/// * **Promo codes** — generate `AIT-XXXX-XXXX` codes + SHA-256 hashes.
/// * **Audit** — every admin action: grants, revokes, promo codes, config.
/// * **Server** — what is configured, and the exact steps still missing.
class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key, this.initialTabIndex = 0, this.onLocked});

  /// Which tab is open first (0 Overview … 7 Audit, 8 Server) — used by the
  /// screenshot harness and the `?admin=demo` link to land on a given tab.
  final int initialTabIndex;

  /// Called instead of `pop()` when this screen is the app's root route (the
  /// `?admin=demo` entry), so the owner can put the student app back.
  final VoidCallback? onLocked;

  void _lock(BuildContext context) {
    TeacherScope.of(context).admin.lock();
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      onLocked?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return DefaultTabController(
      length: 9,
      initialIndex: initialTabIndex.clamp(0, 8),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin console'),
          actions: <Widget>[
            IconButton(
              tooltip: 'Lock',
              onPressed: () => _lock(context),
              icon: const Icon(Icons.lock_outline_rounded),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: <Widget>[
              Tab(text: 'Overview'),
              Tab(text: 'Students'),
              Tab(text: 'Plans'),
              Tab(text: 'Usage'),
              Tab(text: 'API keys'),
              Tab(text: 'App config'),
              Tab(text: 'Promos'),
              Tab(text: 'Audit'),
              Tab(text: 'Server'),
            ],
          ),
        ),
        body: Column(
          children: <Widget>[
            if (services.admin.isDemo)
              AdminDemoBanner(onExit: () => _lock(context)),
            const Expanded(
              child: TabBarView(
                children: <Widget>[
                  _OverviewTab(),
                  AdminUsersScreen(),
                  AdminSubscriptionsScreen(),
                  AdminUsageScreen(),
                  _KeysTab(),
                  _ConfigTab(),
                  _PromosTab(),
                  AdminAuditScreen(),
                  _ServerTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ────────────────────────────── Overview ────────────────────────────────────

/// Server numbers for the Overview tab (`admin_dashboard` + `admin_usage_daily`).
class _OverviewData {
  const _OverviewData({required this.stats, required this.days});

  final AdminDashboardStats stats;
  final List<AdminUsageDay> days;
}

/// Outcome of the `admin_recent_activity` call: rows, a generic failure, or
/// "the server does not have this RPC yet" — in which case the section is
/// hidden instead of showing an error.
class _ActivityResult {
  const _ActivityResult.rows(this.rows)
      : unavailable = false,
        error = null;
  const _ActivityResult.unavailable()
      : rows = null,
        unavailable = true,
        error = null;
  const _ActivityResult.failure(this.error)
      : rows = null,
        unavailable = false;

  final List<AdminActivityRow>? rows;
  final bool unavailable;
  final Object? error;
}

class _OverviewTab extends StatefulWidget {
  const _OverviewTab();

  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab> {
  AdminConsoleService? _console;
  Future<_OverviewData>? _future;
  Future<_ActivityResult>? _activityFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Memoize the console: the non-demo factory mints a fresh HTTP client on
    // every call, so re-fetching here would lose `lastPingMillis` and pile up
    // clients.
    _console ??= TeacherScope.of(context).admin.console();
    if (_console != null) {
      _future ??= _loadData();
      _activityFuture ??= _loadActivity();
    }
  }

  Future<_OverviewData> _loadData() async {
    final AdminConsoleService console = _console!;
    final List<Object> results = await Future.wait(<Future<Object>>[
      console.dashboard(),
      console.usageDaily(days: 7),
    ]);
    return _OverviewData(
      stats: results[0] as AdminDashboardStats,
      days: results[1] as List<AdminUsageDay>,
    );
  }

  Future<_ActivityResult> _loadActivity() async {
    final AdminConsoleService console = _console!;
    try {
      return _ActivityResult.rows(await console.recentActivity());
    } on AdminConsoleException catch (error) {
      if (error.unavailable) return const _ActivityResult.unavailable();
      return _ActivityResult.failure(error);
    } catch (error) {
      return _ActivityResult.failure(error);
    }
  }

  void _reload() {
    setState(() {
      _future = _loadData();
      _activityFuture = _loadActivity();
    });
  }

  void _reloadActivity() {
    setState(() => _activityFuture = _loadActivity());
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final AdminConsoleService? console = _console;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        services.admin,
        services.entitlement,
        services.scans,
      ]),
      builder: (BuildContext context, Widget? _) {
        final snapshot = services.admin.snapshot(
          savedPages: services.scans.records.length,
          scansUsedToday: services.entitlement.scansUsedToday,
          doubtsUsedToday: services.entitlement.doubtsUsedToday,
          premiumActive: services.entitlement.isPremium,
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: <Widget>[
            if (console != null) ...<Widget>[
              FutureBuilder<_OverviewData>(
                future: _future,
                builder:
                    (BuildContext context, AsyncSnapshot<_OverviewData> snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final Object? error = snap.error;
                  if (error != null) {
                    return _InlineError(
                      message: '$error',
                      onRetry: _reload,
                    );
                  }
                  final _OverviewData? data = snap.data;
                  if (data == null) return const SizedBox.shrink();
                  return _ServerOverview(
                    data: data,
                    activityFuture: _activityFuture,
                    onRetryActivity: _reloadActivity,
                  );
                },
              ),
              const SizedBox(height: 4),
              const _SectionTitle('On this device'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _StatCard(
                    compact: true,
                    label: 'Saved pages',
                    value: '${snapshot.savedPages}',
                    icon: Icons.menu_book_rounded,
                  ),
                  _StatCard(
                    compact: true,
                    label: 'Scans today',
                    value: '${snapshot.scansUsedToday}',
                    icon: Icons.photo_camera_rounded,
                  ),
                  _StatCard(
                    compact: true,
                    label: 'Doubts today',
                    value: '${snapshot.doubtsUsedToday}',
                    icon: Icons.help_outline_rounded,
                  ),
                  _StatCard(
                    compact: true,
                    label: 'Plan',
                    value: snapshot.premiumActive ? 'Premium' : 'Free',
                    icon: Icons.workspace_premium_rounded,
                  ),
                  _StatCard(
                    compact: true,
                    label: 'AI Key Hub',
                    value: snapshot.aiHubConfigured ? 'Configured' : 'Setup',
                    icon: Icons.hub_rounded,
                    warn: !snapshot.aiHubConfigured,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (!snapshot.aiHubConfigured)
                const _Banner(
                  color: AppColors.marigold,
                  icon: Icons.hub_outlined,
                  title: 'AI Key Hub needs setup',
                  body: 'Register AI Teacher in the Hub dashboard, then build '
                      'with AI_HUB_TOKEN. The app will use its server fallback '
                      'until the Hub token is configured.',
                ),
              const SizedBox(height: 8),
              Text('Central provider routing',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              const _EmptyNote(
                'Provider keys, failover, quotas and health are managed in the '
                'AI Key Hub dashboard. The app never stores provider API keys.',
              ),
            ] else ...<Widget>[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  _StatCard(
                    label: 'Saved pages',
                    value: '${snapshot.savedPages}',
                    icon: Icons.menu_book_rounded,
                  ),
                  _StatCard(
                    label: 'Scans today',
                    value: '${snapshot.scansUsedToday}',
                    icon: Icons.photo_camera_rounded,
                  ),
                  _StatCard(
                    label: 'Doubts today',
                    value: '${snapshot.doubtsUsedToday}',
                    icon: Icons.help_outline_rounded,
                  ),
                  _StatCard(
                    label: 'Plan',
                    value: snapshot.premiumActive ? 'Premium' : 'Free',
                    icon: Icons.workspace_premium_rounded,
                  ),
                  _StatCard(
                    label: 'AI Key Hub',
                    value: snapshot.aiHubConfigured ? 'Configured' : 'Setup',
                    icon: Icons.hub_rounded,
                    warn: !snapshot.aiHubConfigured,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (!snapshot.aiHubConfigured)
                const _Banner(
                  color: AppColors.marigold,
                  icon: Icons.hub_outlined,
                  title: 'AI Key Hub needs setup',
                  body: 'Register AI Teacher in the Hub dashboard, then build '
                      'with AI_HUB_TOKEN. The app will use its server fallback '
                      'until the Hub token is configured.',
                ),
              const SizedBox(height: 8),
              Text('Central provider routing',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              const _EmptyNote(
                'Provider keys, failover, quotas and health are managed in the '
                'AI Key Hub dashboard. The app never stores provider API keys.',
              ),
            ],
          ],
        );
      },
    );
  }
}

/// The server-backed half of the Overview tab: dashboard stat cards, the
/// 7-day chart and the activity feed.
class _ServerOverview extends StatelessWidget {
  const _ServerOverview({
    required this.data,
    required this.activityFuture,
    required this.onRetryActivity,
  });

  final _OverviewData data;
  final Future<_ActivityResult>? activityFuture;
  final VoidCallback onRetryActivity;

  @override
  Widget build(BuildContext context) {
    final AdminDashboardStats stats = data.stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _StatCard(
              label: 'Students',
              value: formatCompact(stats.usersTotal),
              icon: Icons.groups_rounded,
            ),
            _StatCard(
              label: 'New 7d',
              value: '+${stats.usersNew7d}',
              icon: Icons.person_add_alt_rounded,
            ),
            _StatCard(
              label: 'Premium',
              value: formatCompact(stats.premiumTotal),
              icon: Icons.workspace_premium_rounded,
              hint:
                  '${(stats.premiumShare * 100).toStringAsFixed(0)}% of users',
            ),
            _StatCard(
              label: 'Pages',
              value: formatCompact(stats.pagesTotal),
              icon: Icons.menu_book_rounded,
            ),
            _StatCard(
              label: 'Scans today',
              value: formatCompact(stats.scansToday),
              icon: Icons.photo_camera_rounded,
              hint: '${stats.doubtsToday} doubts',
            ),
            _StatCard(
              label: 'Doubts today',
              value: formatCompact(stats.doubtsToday),
              icon: Icons.help_outline_rounded,
            ),
            _StatCard(
              label: 'Tokens today',
              value: formatCompact(stats.tokensToday),
              icon: Icons.bolt_rounded,
            ),
            _StatCard(
              label: 'Tokens 7d',
              value: formatCompact(stats.tokens7d),
              icon: Icons.insights_rounded,
            ),
            _StatCard(
              label: 'Active 7d',
              value: formatCompact(stats.activeUsers7d),
              icon: Icons.local_fire_department_rounded,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AdminSectionCard(
          title: 'Last 7 days',
          trailing: const Wrap(
            spacing: 8,
            children: <Widget>[
              AdminChip(label: 'Scans', color: AppColors.indigo),
              AdminChip(label: 'Doubts', color: AppColors.mint),
            ],
          ),
          child: AdminBarChart(
            bars: <(String, int, int)>[
              for (final AdminUsageDay day in data.days)
                (formatDayShort(day.day), day.scans, day.doubts),
            ],
          ),
        ),
        FutureBuilder<_ActivityResult>(
          future: activityFuture,
          builder: (BuildContext context, AsyncSnapshot<_ActivityResult> snap) {
            final _ActivityResult? result = snap.data;
            // The server does not have admin_recent_activity yet: hide the
            // section rather than show an error.
            if (result != null && result.unavailable) {
              return const SizedBox.shrink();
            }
            final List<AdminActivityRow>? rows = result?.rows;
            return AdminSectionCard(
              title: 'Recent activity',
              child: rows == null
                  ? snap.error != null || result?.error != null
                      ? _ActivityError(
                          message: '${result?.error ?? snap.error}',
                          onRetry: onRetryActivity,
                        )
                      : const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                  : rows.isEmpty
                      ? const Text(
                          'Nothing yet — this feed fills up as students scan '
                          'and ask doubts.',
                          style: TextStyle(fontSize: 11.5),
                        )
                      : Column(
                          children: <Widget>[
                            for (final AdminActivityRow row in rows)
                              _ActivityRow(row: row),
                          ],
                        ),
            );
          },
        ),
      ],
    );
  }
}

/// One row of the activity feed: an icon per kind, the student's name with
/// their id chip, subject + tokens, and when it happened.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.row});

  final AdminActivityRow row;

  @override
  Widget build(BuildContext context) {
    final IconData icon;
    final Color color;
    switch (row.kind) {
      case 'doubt':
        icon = Icons.help_outline_rounded;
        color = AppColors.mint;
      case 'signup':
        icon = Icons.person_add_alt_rounded;
        color = AppColors.marigold;
      default:
        icon = Icons.photo_camera_rounded;
        color = AppColors.indigo;
    }
    final String when = _formatWhen(row.createdAt);
    final String subtitle = row.isSignup
        ? 'Signed up'
        : row.subject.trim().isNotEmpty
            ? '${row.subject} · ${formatCompact(row.tokens)} tokens'
            : '${formatCompact(row.tokens)} tokens';
    final String detail = when.isEmpty ? subtitle : '$subtitle · $when';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        row.label,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AdminStudentIdChip(fullId: row.userId),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatWhen(DateTime? at) {
  if (at == null) return '';
  final DateTime local = at.toLocal();
  final String hhmm =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime that = DateTime(local.year, local.month, local.day);
  final int diff = today.difference(that).inDays;
  if (diff == 0) return hhmm;
  if (diff == 1) return 'Yesterday';
  const List<String> months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${local.day} ${months[local.month - 1]}';
}

/// Compact error card for sections that live inside a scrolling list (the
/// shared [AdminServerView] hands out a nested ListView, which cannot scroll
/// inside another).
class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.coral.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Could not load',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(message, style: const TextStyle(fontSize: 11.5, height: 1.5)),
          const SizedBox(height: 10),
          FilledButton.tonal(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

class _ActivityError extends StatelessWidget {
  const _ActivityError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Could not load recent activity: $message',
          style: const TextStyle(fontSize: 11.5, height: 1.5),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: onRetry,
          child: const Text('Try again'),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.warn = false,
    this.hint,
    this.compact = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool warn;

  /// Tiny third line (for example the premium share on the Premium card).
  final String? hint;

  /// Smaller variant used for the device row under the server dashboard.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: compact ? 92 : 104,
      padding: EdgeInsets.all(compact ? 10 : 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: warn ? AppColors.coral : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            icon,
            size: compact ? 15 : 18,
            color: warn ? AppColors.coral : AppColors.indigo,
          ),
          SizedBox(height: compact ? 6 : 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 14 : 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 9.5 : 10.5,
              color: AppColors.inkSoft,
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 8.5, color: AppColors.inkSoft),
            ),
        ],
      ),
    );
  }
}

// ────────────────────────────── API keys ────────────────────────────────────

class _KeysTab extends StatelessWidget {
  const _KeysTab();

  @override
  Widget build(BuildContext context) {
    final bool configured = AppConfig.aiHubConfigured;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        _Banner(
          color: configured ? AppColors.mint : AppColors.marigold,
          icon: configured ? Icons.hub_rounded : Icons.hub_outlined,
          title: configured ? 'AI proxy configured' : 'Configure AI proxy',
          body: configured
              ? 'Requests use the authenticated teacher-ai server gate. Hub '
                  'credentials stay in Supabase secrets; check server health separately.'
              : 'Configure SUPABASE_URL and SUPABASE_ANON_KEY. Set '
                  'TEACHER_HUB_APP_ID and TEACHER_HUB_TOKEN only in Supabase secrets.',
        ),
        const SizedBox(height: 12),
        _AdminTile(
          icon: Icons.open_in_new_rounded,
          title: 'Open AI Key Hub dashboard',
          subtitle: 'Manage provider keys, failover, app quota and usage there',
          enabled: true,
          onTap: () async {
            await launchUrl(
              Uri.parse(AppConfig.aiHubDashboardUrl),
              mode: LaunchMode.externalApplication,
            );
          },
        ),
        const SizedBox(height: 12),
        const _EmptyNote(
          'For a new key, add it in the AI Key Hub dashboard under API Keys. '
          'Then add the connected app id “ai-teacher” and use its revocable '
          'app token as the AI_HUB_TOKEN build define. Never paste provider '
          'API keys into this app or commit the app token.',
        ),
      ],
    );
  }
}

// ────────────────────────────── App config ──────────────────────────────────

class _ConfigTab extends StatefulWidget {
  const _ConfigTab();

  @override
  State<_ConfigTab> createState() => _ConfigTabState();
}

class _ConfigTabState extends State<_ConfigTab> {
  late final TextEditingController _video;
  late final TextEditingController _noticeEn;
  late final TextEditingController _noticeBn;
  late final TextEditingController _scans;
  late final TextEditingController _doubts;
  late final TextEditingController _aiNoticeEn;
  late final TextEditingController _aiNoticeBn;
  late final TextEditingController _homeTitleEn;
  late final TextEditingController _homeTitleBn;
  late final TextEditingController _homeTaglineEn;
  late final TextEditingController _homeTaglineBn;
  late final TextEditingController _authTitleEn;
  late final TextEditingController _authTitleBn;
  late final TextEditingController _authSubtitleEn;
  late final TextEditingController _authSubtitleBn;
  late final TextEditingController _calendarBn;
  late final TextEditingController _calendarEn;
  late final TextEditingController _syllabus;
  late bool _maintenance;
  late bool _aiEnabled;
  late bool _realtimeSearch;
  late bool _hubSearch;
  late bool _premiumEnabled;
  late bool _paywallEnabled;
  late bool _guestLogin;
  AdminConsoleService? _console;
  Future<List<AdminAiRequest>>? _recentFuture;
  bool _initialised = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Memoize: the non-demo factory mints a fresh HTTP client per call.
    // The "Recent Deepa answers" section loads here, same lazy pattern as
    // the Promos tab — nothing is fetched at construction.
    _console ??= TeacherScope.of(context).admin.console();
    if (_console != null) {
      _recentFuture ??= _loadRecent();
    }
    if (_initialised) return;
    final settings = TeacherScope.of(context).admin.settings;
    _video = TextEditingController(text: settings.welcomeVideoUrl);
    _noticeEn = TextEditingController(text: settings.noticeEn);
    _noticeBn = TextEditingController(text: settings.noticeBn);
    _scans = TextEditingController(text: '${settings.freeScansPerDay}');
    _doubts = TextEditingController(text: '${settings.freeDoubtsPerDay}');
    _aiNoticeEn = TextEditingController(text: settings.aiEnabledNoticeEn);
    _aiNoticeBn = TextEditingController(text: settings.aiEnabledNoticeBn);
    _homeTitleEn = TextEditingController(text: settings.homeTitleEn);
    _homeTitleBn = TextEditingController(text: settings.homeTitleBn);
    _homeTaglineEn = TextEditingController(text: settings.homeTaglineEn);
    _homeTaglineBn = TextEditingController(text: settings.homeTaglineBn);
    _authTitleEn = TextEditingController(text: settings.authTitleEn);
    _authTitleBn = TextEditingController(text: settings.authTitleBn);
    _authSubtitleEn = TextEditingController(text: settings.authSubtitleEn);
    _authSubtitleBn = TextEditingController(text: settings.authSubtitleBn);
    _calendarBn = TextEditingController(text: settings.boardCalendarBn);
    _calendarEn = TextEditingController(text: settings.boardCalendarEn);
    _syllabus = TextEditingController(text: settings.syllabusOverride);
    _maintenance = settings.maintenanceMode;
    _aiEnabled = settings.aiEnabled;
    _realtimeSearch = settings.realtimeSearchEnabled;
    _hubSearch = settings.hubWebSearchEnabled;
    _premiumEnabled = settings.premiumEnabled;
    _paywallEnabled = settings.paywallEnabled;
    _guestLogin = settings.guestLoginEnabled;
    _initialised = true;
  }

  @override
  void dispose() {
    _video.dispose();
    _noticeEn.dispose();
    _noticeBn.dispose();
    _scans.dispose();
    _doubts.dispose();
    _aiNoticeEn.dispose();
    _aiNoticeBn.dispose();
    _homeTitleEn.dispose();
    _homeTitleBn.dispose();
    _homeTaglineEn.dispose();
    _homeTaglineBn.dispose();
    _authTitleEn.dispose();
    _authTitleBn.dispose();
    _authSubtitleEn.dispose();
    _authSubtitleBn.dispose();
    _calendarBn.dispose();
    _calendarEn.dispose();
    _syllabus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final services = TeacherScope.of(context);
    setState(() => _saving = true);
    final settings = RemoteAppSettings(
      welcomeVideoUrl: _video.text.trim(),
      noticeEn: _noticeEn.text.trim(),
      noticeBn: _noticeBn.text.trim(),
      freeScansPerDay: int.tryParse(_scans.text.trim()) ?? 3,
      freeDoubtsPerDay: int.tryParse(_doubts.text.trim()) ?? 2,
      maintenanceMode: _maintenance,
      aiEnabled: _aiEnabled,
      aiEnabledNoticeEn: _aiNoticeEn.text.trim(),
      aiEnabledNoticeBn: _aiNoticeBn.text.trim(),
      premiumEnabled: _premiumEnabled,
      paywallEnabled: _paywallEnabled,
      homeTitleEn: _homeTitleEn.text.trim(),
      homeTitleBn: _homeTitleBn.text.trim(),
      homeTaglineEn: _homeTaglineEn.text.trim(),
      homeTaglineBn: _homeTaglineBn.text.trim(),
      authTitleEn: _authTitleEn.text.trim(),
      authTitleBn: _authTitleBn.text.trim(),
      authSubtitleEn: _authSubtitleEn.text.trim(),
      authSubtitleBn: _authSubtitleBn.text.trim(),
      guestLoginEnabled: _guestLogin,
    ).copyWith(
      realtimeSearchEnabled: _realtimeSearch,
      hubWebSearchEnabled: _hubSearch,
      boardCalendarBn: _calendarBn.text.trim(),
      boardCalendarEn: _calendarEn.text.trim(),
      syllabusOverride: _syllabus.text.trim(),
    );
    final ok = await services.admin.saveSettings(settings);
    // Mirror the admin's own change into the live control plane so the app they
    // are holding updates immediately, not on the next launch.
    services.remoteConfig.adopt(services.admin.settings);
    if (!mounted) return;
    setState(() => _saving = false);
    final String? error = services.admin.lastSyncError;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Saved on device${services.admin.supabaseConfigured ? ' and pushed to Supabase' : ''}'
              : 'Saved locally — server push failed: $error',
        ),
      ),
    );
  }

  /// Newest 20 Deepa answers for the section at the bottom of the tab.
  Future<List<AdminAiRequest>> _loadRecent() => _console!.recentAiRequests();

  void _refreshRecent() {
    setState(() => _recentFuture = _console?.recentAiRequests());
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        _Field(
          controller: _video,
          label: 'Welcome video URL',
          hint:
              'https://<project>.supabase.co/storage/v1/object/public/videos/welcome.mp4',
        ),
        _Field(
          controller: _noticeEn,
          label: 'Notice banner (English)',
          hint: 'Exam week: new Science chapters added.',
          maxLines: 2,
        ),
        _Field(
          controller: _noticeBn,
          label: 'Notice banner (বাংলা)',
          hint: 'পরীক্ষার সপ্তাহ: নতুন বিজ্ঞান অধ্যায় যোগ হয়েছে।',
          maxLines: 2,
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: _Field(
                controller: _scans,
                label: 'Free scans / day (-1 = ∞)',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Field(
                controller: _doubts,
                label: 'Free doubts / day (-1 = ∞)',
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _maintenance,
          onChanged: (bool value) => setState(() => _maintenance = value),
          title: const Text('Maintenance mode'),
          subtitle: const Text(
            'Shows the maintenance screen instead of the home page.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('AI & cost'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _aiEnabled,
          onChanged: (bool value) => setState(() => _aiEnabled = value),
          title: const Text('AI enabled'),
          subtitle: const Text(
            'Off closes every scan and doubt app-wide and stops all AI spend.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        _Field(
          controller: _aiNoticeEn,
          label: 'When AI is off — message (English)',
          hint: 'e.g. Madam is back at 6pm today.',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _Field(
          controller: _aiNoticeBn,
          label: 'When AI is off — message (বাংলা)',
          maxLines: 2,
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Real-time answers (Deepa)'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _realtimeSearch,
          onChanged: (bool value) => setState(() => _realtimeSearch = value),
          title: const Text('Live news lookup for time-sensitive questions'),
          subtitle: const Text(
            'For a doubt about dates, routines, results or news the '
            'teacher-ai function fetches Google News headlines (cached 12 h) '
            "— or, with Hub search on, Gemini's Google Search grounding — "
            'and Deepa cites them. Off = Deepa answers from memory and '
            'says when it cannot confirm a date.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _hubSearch,
          onChanged: (bool value) => setState(() => _hubSearch = value),
          title: const Text('Deepa-র লাইভ সার্চ (Hub)'),
          subtitle: const Text(
            'Google Search grounding through the AI Key Hub (Gemini). '
            'Off = Google News headlines instead.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 12),
        const _SectionTitle('Exam calendar / routine'),
        _CalendarEditor(
          language: _CalendarLanguage.bangla,
          controller: _calendarBn,
        ),
        const SizedBox(height: 12),
        _CalendarEditor(
          language: _CalendarLanguage.english,
          controller: _calendarEn,
        ),
        const SizedBox(height: 20),
        const SizedBox(height: 20),
        const _SectionTitle(
            'Book contents (WBBSE / NCTB সূচিপত্র) override — JSON'),
        TextField(
          key: const ValueKey<String>('admin-syllabus-override'),
          controller: _syllabus,
          minLines: 4,
          maxLines: 10,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText:
                '{"books":[{"id":"wbbse-9-ganitprakash","classLevels":[9],'
                '"subject":"Mathematics","titleBn":"গণিতপ্রকাশ",'
                '"chapters":[{"no":1,"nameBn":"বাস্তব সংখ্যা"}]}],"remove":[]}',
            helperText: 'Same id replaces the bundled book, a new id adds one, '
                '"remove" drops one. Saved to app_config.syllabus_override '
                '(migration 0027); students see it on the next launch or resume.',
            helperMaxLines: 3,
          ),
        ),
        const _SectionTitle('Monetisation'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _premiumEnabled,
          onChanged: (bool value) => setState(() => _premiumEnabled = value),
          title: const Text('Premium tab enabled'),
          subtitle: const Text(
            'Off hides the Premium tab entirely — the free-first launch.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _paywallEnabled,
          onChanged: _premiumEnabled
              ? (bool value) => setState(() => _paywallEnabled = value)
              : null,
          title: const Text('Paywall purchase buttons'),
          subtitle: const Text(
            'Off shows a friendly limit message instead of asking for money.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Home screen copy'),
        _Field(controller: _homeTitleEn, label: 'Home title (English)'),
        const SizedBox(height: 10),
        _Field(controller: _homeTitleBn, label: 'Home title (বাংলা)'),
        const SizedBox(height: 10),
        _Field(
          controller: _homeTaglineEn,
          label: 'Home tagline (English)',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _Field(
          controller: _homeTaglineBn,
          label: 'Home tagline (বাংলা)',
          maxLines: 2,
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Login screen'),
        _Field(controller: _authTitleEn, label: 'Login title (English)'),
        const SizedBox(height: 10),
        _Field(controller: _authTitleBn, label: 'Login title (বাংলা)'),
        const SizedBox(height: 10),
        _Field(
          controller: _authSubtitleEn,
          label: 'Login subtitle (English)',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _Field(
          controller: _authSubtitleBn,
          label: 'Login subtitle (বাংলা)',
          maxLines: 2,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _guestLogin,
          onChanged: (bool value) => setState(() => _guestLogin = value),
          title: const Text('Allow “continue as guest”'),
          subtitle: const Text(
            'Off forces a real account before the app opens.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : () => unawaited(_save()),
          child: Text(_saving ? 'Saving…' : 'Save configuration'),
        ),
        const SizedBox(height: 6),
        const Text(
          'Deepa picks up a save within about a minute.',
          style: TextStyle(fontSize: 11, color: AppColors.inkSoft),
        ),
        const SizedBox(height: 8),
        _EmptyNote(
          services.admin.supabaseConfigured
              ? 'Pushes to the admin-config Edge Function, which re-checks '
                  'is_admin() before writing app_config.'
              : 'Supabase URL is not set in this build, so changes stay on this '
                  'device. Add SUPABASE_URL / SUPABASE_ANON_KEY dart-defines and '
                  'deploy the admin-config function to sync to every student.',
        ),
        if (_console != null) ...<Widget>[
          const SizedBox(height: 28),
          Row(
            children: <Widget>[
              const Expanded(
                child: _SectionTitle('Recent Deepa answers'),
              ),
              IconButton(
                tooltip: 'Refresh',
                visualDensity: VisualDensity.compact,
                onPressed: _refreshRecent,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          _RecentAnswers(future: _recentFuture!),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            letterSpacing: 0.9,
            fontWeight: FontWeight.w700,
            color: AppColors.inkSoft,
          ),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final int maxLines;

  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          hintMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

// ────────────────────────────── Promos ──────────────────────────────────────

class _PromosTab extends StatefulWidget {
  const _PromosTab();

  @override
  State<_PromosTab> createState() => _PromosTabState();
}

class _PromosTabState extends State<_PromosTab> {
  int _count = 5;
  List<PromoCode> _newCodes = const <PromoCode>[];
  bool _creating = false;
  AdminConsoleService? _console;
  Future<List<AdminPromoCodeRow>>? _listFuture;
  final TextEditingController _note = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Memoize: the non-demo factory mints a fresh HTTP client per call.
    _console ??= TeacherScope.of(context).admin.console();
    if (_console != null) {
      _listFuture ??= _console!.promoCodes();
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() => _listFuture = _console?.promoCodes());
  }

  Future<void> _generate() async {
    final AdminConsoleService? console = _console;
    final List<PromoCode> codes =
        AdminService.generatePromoCodes(count: _count);
    if (console == null) {
      // Device-only build: nothing to store against, keep the old behaviour.
      setState(() => _newCodes = codes);
      return;
    }
    setState(() => _creating = true);
    try {
      await console.createPromoCodes(
        codes: codes.map((PromoCode code) => code.code).toList(),
        note: _note.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _newCodes = codes;
        _creating = false;
        _note.clear();
        _listFuture = console.promoCodes();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${codes.length} codes created and stored')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create codes: $error')),
      );
    }
  }

  Future<void> _revoke(AdminPromoCodeRow row) async {
    final AdminConsoleService? console = _console;
    if (console == null) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Revoke this code?'),
        content: Text(
          '${row.codeHint} will stop working immediately. A student who already '
          'redeemed it keeps premium until their plan expires.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await console.revokePromoCode(sha256: row.sha256);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('Code revoked')));
      _reload();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AdminConsoleService? console = _console;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        TextField(
          controller: _note,
          maxLines: 1,
          decoration: const InputDecoration(
            labelText: 'Note for these codes (optional)',
            hintText: 'Facebook study group — 20 codes',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        // Wrap, not Row: on a 360 px phone at 1.3× text the Generate button
        // drops to a second line instead of overflowing.
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            const Text('How many codes?'),
            DropdownButton<int>(
              value: _count,
              items: const <int>[1, 5, 10, 25]
                  .map((int n) => DropdownMenuItem<int>(
                        value: n,
                        child: Text('$n'),
                      ))
                  .toList(),
              onChanged: (int? value) =>
                  setState(() => _count = value ?? _count),
            ),
            FilledButton(
              onPressed: _creating ? null : () => unawaited(_generate()),
              child: Text(_creating ? 'Creating…' : 'Generate'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_newCodes.isNotEmpty) ...<Widget>[
          AdminSectionCard(
            title: 'Copy these codes now',
            trailing: TextButton(
              onPressed: () => setState(() => _newCodes = const <PromoCode>[]),
              child: const Text('Done'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Shown once. After you tap Done, only the hints below stay '
                  'visible — the clear codes are never stored by the server.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: AppColors.inkSoft,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text: _newCodes
                            .map((PromoCode c) => c.csvLine)
                            .join('\n'),
                      ),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('code,hash copied to clipboard')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copy code,hash list'),
                ),
                const SizedBox(height: 12),
                ..._newCodes.map(
                  (PromoCode code) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.mint.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SelectableText(
                          code.code,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          code.sha256,
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.inkSoft,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (console == null)
          const _EmptyNote(
            'Server session needed to list and revoke stored codes. Codes '
            'generated here still work through the hashes shipped in the '
            'build, but nothing is saved to the promo_codes table yet.',
          )
        else
          FutureBuilder<List<AdminPromoCodeRow>>(
            future: _listFuture,
            builder: (BuildContext context,
                AsyncSnapshot<List<AdminPromoCodeRow>> snap) {
              if (snap.connectionState == ConnectionState.waiting &&
                  !snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final Object? error = snap.error;
              if (error != null) {
                return _InlineError(
                  message: '$error',
                  onRetry: _reload,
                );
              }
              final List<AdminPromoCodeRow> rows =
                  snap.data ?? const <AdminPromoCodeRow>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _SectionTitle('Stored codes'),
                  const SizedBox(height: 8),
                  if (rows.isEmpty)
                    const _EmptyNote(
                      'No promo codes stored yet — generate the first batch '
                      'above. Codes appear here with their redeemed-by once '
                      'students use them.',
                    )
                  else
                    for (final AdminPromoCodeRow row in rows)
                      _PromoRow(
                        row: row,
                        onRevoke: () => unawaited(_revoke(row)),
                      ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// One stored promo code: the masked hint, its note, when it was created, who
/// redeemed it (name + id) or `unused`, and a revoke action.
class _PromoRow extends StatelessWidget {
  const _PromoRow({required this.row, required this.onRevoke});

  final AdminPromoCodeRow row;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final bool redeemed = row.isRedeemed;
    final String redeemedName = row.redeemedByName.trim().isNotEmpty
        ? row.redeemedByName.trim()
        : row.redeemedStudentId.isNotEmpty
            ? 'Student ${row.redeemedStudentId}'
            : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  row.codeHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontFamily: 'monospace',
                    fontSize: 13,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              AdminChip(
                label: redeemed ? 'Redeemed' : 'unused',
                color: redeemed ? AppColors.mint : AppColors.inkSoft,
              ),
              IconButton(
                tooltip: 'Revoke',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                onPressed: onRevoke,
              ),
            ],
          ),
          if (row.note.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                row.note,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, height: 1.4),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'Created ${formatDay(row.createdAt)}'
            '${row.createdBy.trim().isEmpty ? '' : ' · by ${row.createdBy}'}',
            style: const TextStyle(fontSize: 10.5, color: AppColors.inkSoft),
          ),
          if (redeemed) ...<Widget>[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  'Redeemed by $redeemedName',
                  style: const TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                if ((row.redeemedBy ?? '').isNotEmpty)
                  AdminStudentIdChip(fullId: row.redeemedBy!),
                if (row.redeemedAt != null)
                  Text(
                    'on ${formatDay(row.redeemedAt)}',
                    style: const TextStyle(
                        fontSize: 10.5, color: AppColors.inkSoft),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ────────────────────────────── Server ──────────────────────────────────────

/// Outcome of the one-shot database schema check above the ping row
/// (`admin_server_info()`, migration `0021_admin_server_info.sql`).
class _SchemaReport {
  const _SchemaReport({
    this.info,
    this.v2Present,
    required this.isInStep,
    this.error,
  });

  /// What `admin_server_info()` answered — non-null when the RPC exists.
  final AdminServerInfo? info;

  /// Only set when the RPC is missing (not applied yet): whether `admin_ping()`
  /// works, i.e. the console v2 bundle
  /// ([AdminConsoleService.consoleV2MigrationFile]) is applied but the schema
  /// RPC ([AdminConsoleService.requiredMigrationFile]) is not (`true`), or
  /// neither is (`false`).
  final bool? v2Present;

  final bool isInStep;

  /// Anything else that went wrong (non-"not found" failure, or the
  /// `admin_ping()` probe failed for a different reason).
  final Object? error;
}

class _ServerTab extends StatefulWidget {
  const _ServerTab();

  @override
  State<_ServerTab> createState() => _ServerTabState();
}

class _ServerTabState extends State<_ServerTab> {
  AdminConsoleService? _console;
  Future<DateTime>? _pingFuture;
  Future<_SchemaReport>? _schemaFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Memoize: the non-demo factory mints a fresh HTTP client per call, and
    // `lastPingMillis` only lives on the instance that ran the ping.
    _console ??= TeacherScope.of(context).admin.console();
    if (_console != null) {
      _pingFuture ??= _ping();
      _schemaFuture ??= _checkSchema();
    }
  }

  Future<DateTime> _ping() => _console!.ping();

  /// One-shot schema check for the card above the ping row. Never throws;
  /// every outcome is rendered.
  Future<_SchemaReport> _checkSchema() async {
    final AdminConsoleService console = _console!;
    try {
      final AdminServerInfo info = await console.serverInfo();
      return _SchemaReport(info: info, isInStep: info.isInStep);
    } on AdminConsoleException catch (error) {
      if (error.unavailable) {
        // The schema RPC itself is missing — figure out whether the console v2
        // bundle is there at all by probing `admin_ping()`.
        try {
          await console.ping();
          // 0020 applied, only 0021 is missing.
          return const _SchemaReport(v2Present: true, isInStep: false);
        } on AdminConsoleException catch (pingError) {
          if (pingError.unavailable) {
            // Neither migration is applied.
            return const _SchemaReport(v2Present: false, isInStep: false);
          }
          return _SchemaReport(isInStep: false, error: pingError.message);
        } catch (pingError) {
          return _SchemaReport(isInStep: false, error: '$pingError');
        }
      }
      return _SchemaReport(isInStep: false, error: error.message);
    } catch (error) {
      return _SchemaReport(isInStep: false, error: '$error');
    }
  }

  void _retry() {
    if (_console == null) return;
    setState(() {
      _pingFuture = _ping();
      _schemaFuture = _checkSchema();
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final AdminConsoleService? console = _console;
    final List<(String, bool, String)> rows = <(String, bool, String)>[
      (
        'AI Key Hub',
        AppConfig.aiHubConfigured,
        AppConfig.aiHubConfigured
            ? 'Proxy configured — server credentials must be checked separately.'
            : 'Configure Supabase and the teacher-ai server secrets.',
      ),
      (
        'Supabase (app backend)',
        services.admin.supabaseConfigured,
        services.admin.supabaseConfigured
            ? 'URL set — entitlement, usage ledger and app_config live there.'
            : 'Add SUPABASE_URL + SUPABASE_ANON_KEY dart-defines.',
      ),
      (
        'Server-gated AI',
        AppConfig.aiHubConfigured,
        'Authenticated teacher-ai proxy; no client fallback. '
            'Verified admins have unlimited app quota, not unlimited provider budget.',
      ),
      (
        'Play Billing products',
        true,
        'ai_teacher_premium_monthly / ai_teacher_premium_yearly — must exist in '
            'the Play Console with the same ids.',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        if (console != null) ...<Widget>[
          _SchemaCard(
            future: _schemaFuture ??= _checkSchema(),
            onRetry: _retry,
          ),
          _PingRow(
            future: _pingFuture ??= _ping(),
            console: console,
            onRetry: _retry,
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: _EmptyNote(
              'Server session needed for the live ping. Sign in with an admin '
              'account (or open the sample-data preview) to measure the round '
              'trip to admin_ping().',
            ),
          ),
        for (final (String label, bool ok, String detail) in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  ok ? Icons.check_circle_rounded : Icons.pending_outlined,
                  color: ok ? AppColors.mint : AppColors.marigold,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        const _EmptyNote(
          'Add provider keys, connected-app quotas and the AI Teacher app token '
          'in the AI Key Hub dashboard. The per-app token is supplied to the '
          'approved build workflow as AI_HUB_TOKEN. See docs/AI_KEY_HUB_SETUP.md.',
        ),
      ],
    );
  }
}

/// Live round-trip row for the Server tab (`admin_ping()`): shows the latency
/// next to "Supabase reachable", a retry button, and "not reachable" on error.
class _PingRow extends StatelessWidget {
  const _PingRow({
    required this.future,
    required this.console,
    required this.onRetry,
  });

  final Future<DateTime> future;
  final AdminConsoleService console;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DateTime>(
      future: future,
      builder: (BuildContext context, AsyncSnapshot<DateTime> snap) {
        final Widget icon;
        final String title;
        final String subtitle;
        if (snap.connectionState == ConnectionState.waiting) {
          icon = const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
          title = 'Supabase ping…';
          subtitle = 'Calling admin_ping()…';
        } else if (snap.hasError) {
          icon = const Icon(
            Icons.error_outline_rounded,
            color: AppColors.coral,
            size: 20,
          );
          title = 'Supabase not reachable';
          subtitle = '${snap.error}';
        } else {
          final int? millis = console.lastPingMillis;
          final DateTime? at = snap.data;
          icon = const Icon(
            Icons.check_circle_rounded,
            color: AppColors.mint,
            size: 20,
          );
          title = millis != null
              ? 'Supabase reachable · $millis ms'
              : 'Supabase reachable';
          subtitle = at != null
              ? 'admin_ping() answered at ${formatDay(at)} · '
                  '${at.hour.toString().padLeft(2, '0')}:'
                  '${at.minute.toString().padLeft(2, '0')}'
              : 'admin_ping() answered.';
        }
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: 20, child: Center(child: icon)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Retry',
                visualDensity: VisualDensity.compact,
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Database schema verdict for the Server tab (`admin_server_info()`):
/// mint when in step / ahead of the build, marigold when the schema RPC is
/// missing but the console v2 bundle is in, coral when neither is — with the
/// exact file to apply.
class _SchemaCard extends StatelessWidget {
  const _SchemaCard({required this.future, required this.onRetry});

  final Future<_SchemaReport> future;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_SchemaReport>(
      future: future,
      builder: (BuildContext context, AsyncSnapshot<_SchemaReport> snap) {
        final Widget icon;
        final Color tint;
        final String title;
        final String subtitle;
        if (snap.connectionState == ConnectionState.waiting) {
          icon = const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
          tint = AppColors.marigold;
          title = 'Database schema…';
          subtitle = 'Calling '
              '${AdminConsoleService.requiredMigrationName}()…';
        } else if (snap.hasError) {
          icon = const Icon(
            Icons.error_outline_rounded,
            color: AppColors.coral,
            size: 20,
          );
          tint = AppColors.coral;
          title = 'Database schema';
          subtitle = 'Schema check failed: ${snap.error}';
        } else {
          final _SchemaReport report = snap.requireData;
          final AdminServerInfo? info = report.info;
          if (info != null && report.isInStep) {
            icon = const Icon(
              Icons.check_circle_rounded,
              color: AppColors.mint,
              size: 20,
            );
            tint = AppColors.mint;
            title = 'Database up to date';
            subtitle = 'Latest migration `${info.latestMigrationName}` '
                '(`${info.latestMigrationVersion}`) · '
                '${info.migrationsApplied} applied · '
                'Postgres ${info.postgresMajor}';
          } else if (info != null && info.isAhead) {
            icon = const Icon(
              Icons.check_circle_rounded,
              color: AppColors.mint,
              size: 20,
            );
            tint = AppColors.mint;
            title = 'Database is ahead of this build';
            subtitle = 'Latest migration `${info.latestMigrationName}` — '
                'update the app when convenient';
          } else if (info != null) {
            // RPC answered but reports no tracked migrations — unusual.
            icon = const Icon(
              Icons.info_outline_rounded,
              color: AppColors.marigold,
              size: 20,
            );
            tint = AppColors.marigold;
            title = 'Database reports no tracked migrations';
            subtitle = 'Postgres ${info.postgresMajor} · expected '
                '`${AdminConsoleService.requiredMigrationName}` '
                '(`${AdminConsoleService.requiredMigrationFile}`).';
          } else if (report.v2Present == true) {
            icon = const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.marigold,
              size: 20,
            );
            tint = AppColors.marigold;
            title = 'Database is one migration behind';
            subtitle = '0020 applied, but '
                '`${AdminConsoleService.requiredMigrationFile}` is missing — '
                'apply it (Supabase → SQL editor)';
          } else if (report.v2Present == false) {
            icon = const Icon(
              Icons.error_outline_rounded,
              color: AppColors.coral,
              size: 20,
            );
            tint = AppColors.coral;
            title = 'Console RPCs missing';
            subtitle = 'Console RPCs missing — apply '
                '`${AdminConsoleService.consoleV2MigrationFile}`, then '
                '`${AdminConsoleService.requiredMigrationFile}`';
          } else {
            icon = const Icon(
              Icons.error_outline_rounded,
              color: AppColors.coral,
              size: 20,
            );
            tint = AppColors.coral;
            title = 'Database schema';
            subtitle = 'Schema check failed: ${report.error}';
          }
        }
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: 20, child: Center(child: icon)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Retry',
                visualDensity: VisualDensity.compact,
                onPressed: onRetry,
                icon: Icon(Icons.refresh_rounded, size: 20, color: tint),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ────────────────────────────── Shared bits ─────────────────────────────────

class _AdminTile extends StatelessWidget {
  const _AdminTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        // Material (not a coloured Container) so the ListTile's ink splash
        // has a surface to paint on — Flutter 3.50 asserts on the other.
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            onTap: enabled ? onTap : null,
            leading: CircleAvatar(
              backgroundColor: AppColors.indigo.withValues(alpha: 0.1),
              child: Icon(icon, color: AppColors.indigo, size: 20),
            ),
            title: Text(title,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5)),
            trailing: const Icon(Icons.chevron_right_rounded),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(body,
                    style: const TextStyle(fontSize: 11.5, height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          height: 1.5,
          color: AppColors.inkSoft,
        ),
      ),
    );
  }
}

// ────────────────────────────── Recent Deepa answers ───────────────────────

const List<String> _monthShort = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// `09:42` when [at] is today, else `28 Nov 09:42` (no intl dependency).
String _formatRowWhen(DateTime at) {
  final String hm = '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  final DateTime now = DateTime.now();
  if (at.year == now.year && at.month == now.month && at.day == now.day) {
    return hm;
  }
  return '${at.day} ${_monthShort[at.month - 1]} $hm';
}

/// The Config tab's grounding view: the newest answers from
/// `admin_recent_ai_requests`. Renders inside the tab's own scrollable ListView
/// — a plain Column, never a nested ListView with shrinkWrap.
class _RecentAnswers extends StatelessWidget {
  const _RecentAnswers({required this.future});

  final Future<List<AdminAiRequest>> future;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdminAiRequest>>(
      future: future,
      builder:
          (BuildContext context, AsyncSnapshot<List<AdminAiRequest>> snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 24,
              height: 24,
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          );
        }
        if (snap.hasError) {
          // Covers `unavailable` (migration 0025 missing) and anything else:
          // one muted line, the tab stays usable, nothing throws.
          return const _MutedLine(
            'Recent answers need migration 0025 (admin_recent_ai_requests).',
          );
        }
        final List<AdminAiRequest> rows = snap.data ?? const <AdminAiRequest>[];
        if (rows.isEmpty) {
          return const _MutedLine('No answers yet.');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (final AdminAiRequest row in rows.take(20))
              _AiRequestRow(row: row),
          ],
        );
      },
    );
  }
}

/// One Deepa answer: local time, student (name + id), action, failed state,
/// grounding + latency.
class _AiRequestRow extends StatelessWidget {
  const _AiRequestRow({required this.row});

  final AdminAiRequest row;

  @override
  Widget build(BuildContext context) {
    final DateTime at = row.createdAt.toLocal();
    final bool failed = row.status == 'failed';
    final bool grounded = row.grounded == true;
    final String groundText = grounded
        ? (row.sources != null
            ? '✓ grounded · ${row.sources} sources'
            : '✓ grounded')
        : 'plain';
    final String? latency = row.latencyMs == null
        ? null
        : '· ${(row.latencyMs! / 1000).toStringAsFixed(1)} s';
    // Material (not a coloured Container) so the ink splash has a surface to
    // paint on — Flutter 3.50 asserts on the Container variant.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    _formatRowWhen(at),
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: AppColors.inkSoft,
                    ),
                  ),
                  Text(
                    row.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (row.userId.isNotEmpty)
                    AdminStudentIdChip(fullId: row.userId),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    row.action,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkSoft,
                    ),
                  ),
                  if (failed)
                    const Text(
                      'failed',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.coral,
                      ),
                    ),
                  Text(
                    groundText,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: grounded ? AppColors.mint : AppColors.inkSoft,
                    ),
                  ),
                  if (latency != null)
                    Text(
                      latency,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.inkSoft,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One muted line — used by the section for its note states.
class _MutedLine extends StatelessWidget {
  const _MutedLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          height: 1.45,
          color: AppColors.inkSoft,
        ),
      ),
    );
  }
}

// ────────────────────────────── Exam calendar / routine ─────────────────────

/// The two languages the structured calendar form edits, one list each.
/// Deepa shows only one calendar — the one matching the student's question.
enum _CalendarLanguage { bangla, english }

/// Parse a saved `board_calendar_…` value into (name, date) rows.
///
/// One entry per line, `<name> — <date>` (space, em dash U+2014, space); the
/// date may be empty (`<name>` alone). Blank lines and leading bullet markers
/// (`- `, `• `, `* `, `– `) are dropped, and the split happens at the FIRST
/// separator (` — `, ` – `, ` - `) — so a line with no separator becomes a
/// name-only row and previously pasted free text opens as line-per-entry.
List<(String, String)> _parseCalendarLines(String raw) {
  const List<String> bullets = <String>['- ', '• ', '* ', '– '];
  const List<String> separators = <String>[' — ', ' – ', ' - '];
  final List<(String, String)> rows = <(String, String)>[];
  for (String line in raw.split('\n')) {
    line = line.trim();
    if (line.isEmpty) continue;
    for (final String bullet in bullets) {
      if (line.startsWith(bullet)) {
        line = line.substring(bullet.length).trim();
        break;
      }
    }
    String name = line;
    String date = '';
    for (final String separator in separators) {
      final int idx = line.indexOf(separator);
      if (idx != -1) {
        name = line.substring(0, idx).trim();
        date = line.substring(idx + separator.length).trim();
        break;
      }
    }
    if (name.isEmpty && date.isEmpty) continue;
    rows.add((name, date));
  }
  return rows;
}

/// Serialise rows back to the saved one-line-per-entry form: `<name> —
/// <date>` (or just `<name>`), empty-name rows dropped, trimmed, joined with
/// `\n`. Canonical text round-trips byte-for-byte.
String _serializeCalendarLines(List<(String, String)> rows) {
  final List<String> lines = <String>[];
  for (final (String name, String date) in rows) {
    final String n = name.trim();
    final String d = date.trim();
    if (n.isEmpty) continue;
    lines.add(d.isEmpty ? n : '$n — $d');
  }
  return lines.join('\n');
}

/// Structured one-line-per-entry editor for one language of the exam
/// calendar. Keeps its own row controllers, parses the parent's saved text in
/// initState, and re-writes the serialised text into the parent on **every
/// keystroke** — so the `_save()` path is unchanged.
class _CalendarEditor extends StatefulWidget {
  const _CalendarEditor({
    required this.language,
    required this.controller,
  });

  final _CalendarLanguage language;

  /// The parent's controller — always carries the serialised text.
  final TextEditingController controller;

  @override
  State<_CalendarEditor> createState() => _CalendarEditorState();
}

class _CalendarRow {
  _CalendarRow(String name, String date)
      : name = TextEditingController(text: name),
        date = TextEditingController(text: date);

  final TextEditingController name;
  final TextEditingController date;

  void dispose() {
    name.dispose();
    date.dispose();
  }
}

class _CalendarEditorState extends State<_CalendarEditor> {
  final List<_CalendarRow> _rows = <_CalendarRow>[];

  bool get _isBangla => widget.language == _CalendarLanguage.bangla;
  String get _nameLabel => _isBangla ? 'নাম' : 'Name';
  String get _dateLabel => _isBangla ? 'তারিখ' : 'Date';
  String get _addLabel => _isBangla ? '+ লাইন যোগ করুন' : '+ Add line';
  String get _previewTitle =>
      _isBangla ? 'Deepa যা দেখবে (বাংলা)' : 'Deepa will see (English)';
  String get _emptyPreview => _isBangla
      ? '— খালি: Deepa ক্যালেন্ডার ব্যবহার করবে না —'
      : '— empty: Deepa will not use a calendar —';
  String get _removeTooltip => _isBangla ? 'লাইন মুছুন' : 'Remove line';

  @override
  void initState() {
    super.initState();
    for (final (String name, String date)
        in _parseCalendarLines(widget.controller.text)) {
      _addRow(name, date, notify: false);
    }
    // Normalise the in-memory save text to the canonical serialised form —
    // byte-for-byte for already-correct input, bullets/blanks cleaned for
    // legacy pasted text.
    widget.controller.text = _serializedNow;
  }

  @override
  void dispose() {
    for (final _CalendarRow row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  void _addRow(String name, String date, {bool notify = true}) {
    final _CalendarRow row = _CalendarRow(name, date);
    row.name.addListener(_changed);
    row.date.addListener(_changed);
    _rows.add(row);
    if (notify) {
      _changed();
    }
  }

  void _removeRow(int index) {
    final _CalendarRow row = _rows.removeAt(index);
    row.name.removeListener(_changed);
    row.date.removeListener(_changed);
    row.dispose();
    _changed();
  }

  String get _serializedNow => _serializeCalendarLines(<(String, String)>[
        for (final _CalendarRow row in _rows) (row.name.text, row.date.text),
      ]);

  /// Every keystroke re-serialises into the parent controller, then rebuilds
  /// the preview — the parent still owns nothing but the controller.
  void _changed() {
    widget.controller.text = _serializedNow;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final String serialized = _serializedNow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int i = 0; i < _rows.length; i++)
          Row(
            key: ObjectKey(_rows[i]),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 5,
                child: _Field(controller: _rows[i].name, label: _nameLabel),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: _Field(controller: _rows[i].date, label: _dateLabel),
              ),
              SizedBox(
                width: 40,
                child: IconButton(
                  tooltip: _removeTooltip,
                  visualDensity: VisualDensity.compact,
                  iconSize: 28,
                  onPressed: () => _removeRow(i),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _addRow('', ''),
            child: Text(_addLabel),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _previewTitle,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: AppColors.inkSoft,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            serialized.isEmpty ? _emptyPreview : serialized,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              height: 1.5,
              color: serialized.isEmpty ? AppColors.inkSoft : AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}
