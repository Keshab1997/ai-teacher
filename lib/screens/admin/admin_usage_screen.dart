import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// One page of AI usage data: the dashboard counters, a per-day chart and the
/// heaviest users (cost control). Backed by `admin_dashboard`,
/// `admin_usage_daily` and `admin_usage_top_users`.
///
/// The expensive rows are the interesting ones, so every heaviest user carries
/// `ID 3F9C1E2A`, an email line and a tap-through sheet with the full id, the
/// class, the plan and the scan/doubt/token split. Both tables export as CSV
/// (clipboard + a selectable preview), which is what a quota conversation or a
/// Play refund actually needs.
class _UsageBundle {
  const _UsageBundle({
    required this.stats,
    required this.days,
    required this.top,
  });

  final AdminDashboardStats stats;
  final List<AdminUsageDay> days;
  final List<AdminUsageUser> top;
}

class AdminUsageScreen extends StatefulWidget {
  const AdminUsageScreen({super.key});

  @override
  State<AdminUsageScreen> createState() => _AdminUsageScreenState();
}

class _AdminUsageScreenState extends State<AdminUsageScreen> {
  int _days = 14;
  Future<_UsageBundle>? _future;

  AdminConsoleService? get _console => TeacherScope.of(context).admin.console();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<_UsageBundle> _load() async {
    final AdminConsoleService? console = _console;
    if (console == null) {
      return const _UsageBundle(
        stats: AdminDashboardStats(),
        days: <AdminUsageDay>[],
        top: <AdminUsageUser>[],
      );
    }
    final List<Object> results = await Future.wait(<Future<Object>>[
      console.dashboard(),
      console.usageDaily(days: _days),
      console.usageTopUsers(days: _days),
    ]);
    return _UsageBundle(
      stats: results[0] as AdminDashboardStats,
      days: results[1] as List<AdminUsageDay>,
      top: results[2] as List<AdminUsageUser>,
    );
  }

  void _reload() {
    // Work first, then a *synchronous* state update: a setState callback that
    // returns a Future throws in debug builds.
    final Future<_UsageBundle> next = _load();
    setState(() {
      _future = next;
    });
  }

  /// Clipboard + a selectable preview. Shared by both tables — no share sheet,
  /// no file pickers, identical behaviour on the web preview.
  Future<void> _exportCsv({
    required String title,
    required String csv,
    required int rowCount,
  }) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (rowCount == 0) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Nothing to export yet.')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('$title · $rowCount rows'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(
              csv,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                height: 1.45,
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Copied — close'),
          ),
        ],
      ),
    );
  }

  void _exportDaily(List<AdminUsageDay> days) {
    unawaited(_exportCsv(
      title: 'Daily usage CSV',
      rowCount: days.length,
      csv: _dailyCsv(days),
    ));
  }

  void _exportUsers(List<AdminUsageUser> users) {
    unawaited(_exportCsv(
      title: 'Top users CSV',
      rowCount: users.length,
      csv: _usersCsv(users),
    ));
  }

  /// The heaviest-user drill-down. The row is a 30-day aggregate, so the sheet
  /// also looks the student up by id (`admin_users_page` matches an id prefix,
  /// and the full uuid hits) and shows the profile block while it loads.
  Future<void> _showStudent(AdminUsageUser user) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => _StudentSheet(
        user: user,
        days: _days,
        console: _console,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_console == null) {
      return const AdminNeedsSession(what: 'AI usage');
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: <Widget>[
              // Expanded + Wrap: on a 360 px phone at 1.3× text the range
              // chips fold instead of overflowing.
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final int option in <int>[7, 14, 30, 90])
                      ChoiceChip(
                        label: Text('${option}d'),
                        selected: _days == option,
                        onSelected: (_) {
                          _days = option;
                          _reload();
                        },
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _reload,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
        ),
        Expanded(
          child: AdminServerView<_UsageBundle>(
            future: _future ??= _load(),
            onRetry: () async => _reload(),
            builder: (BuildContext context, _UsageBundle data) {
              final List<AdminUsageDay> days = data.days;
              final int scans =
                  days.fold<int>(0, (int s, AdminUsageDay d) => s + d.scans);
              final int doubts =
                  days.fold<int>(0, (int s, AdminUsageDay d) => s + d.doubts);
              final int tokens =
                  days.fold<int>(0, (int s, AdminUsageDay d) => s + d.tokens);
              final double perDay = days.isEmpty ? 0 : tokens / days.length;
              final int busiest = days.fold<int>(
                0,
                (int s, AdminUsageDay d) => d.calls > s ? d.calls : s,
              );

              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        _UsageStat(
                          label: 'Students',
                          value: formatCompact(data.stats.usersTotal),
                          hint: '+${data.stats.usersNew7d} this week',
                          color: AppColors.indigo,
                        ),
                        _UsageStat(
                          label: 'Premium',
                          value: formatCompact(data.stats.premiumTotal),
                          hint:
                              '${(data.stats.premiumShare * 100).toStringAsFixed(0)}% of users',
                          color: AppColors.mint,
                        ),
                        _UsageStat(
                          label: 'Active 7d',
                          value: formatCompact(data.stats.activeUsers7d),
                          hint: 'used AI this week',
                          color: AppColors.plum,
                        ),
                        _UsageStat(
                          label: 'Tokens 7d',
                          value: formatCompact(data.stats.tokens7d),
                          hint:
                              '${formatCompact(data.stats.tokensToday)} today',
                          color: AppColors.marigold,
                        ),
                        _UsageStat(
                          label: 'Scans today',
                          value: formatCompact(data.stats.scansToday),
                          hint: '${data.stats.doubtsToday} doubts',
                          color: AppColors.coral,
                        ),
                        _UsageStat(
                          label: 'Pages saved',
                          value: formatCompact(data.stats.pagesTotal),
                          hint: 'all students',
                          color: AppColors.inkSoft,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    AdminSectionCard(
                      title: 'Last $_days days',
                      trailing: const Wrap(
                        spacing: 8,
                        children: <Widget>[
                          AdminChip(label: 'Scans', color: AppColors.indigo),
                          AdminChip(label: 'Doubts', color: AppColors.mint),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (days.isEmpty)
                            const Text(
                              'No usage rows yet — the `explain` function writes '
                              'them.',
                              style: TextStyle(fontSize: 11.5),
                            )
                          else ...<Widget>[
                            AdminBarChart(
                              bars: <(String, int, int)>[
                                for (final AdminUsageDay day in days)
                                  (
                                    formatDayShort(day.day),
                                    day.scans,
                                    day.doubts,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '$scans scans + $doubts doubts = ${formatCompact(scans + doubts)} AI calls · '
                              'busiest day $busiest · ${formatCompact(tokens)} tokens '
                              '(${formatCompact(perDay.round())}/day)',
                              style: const TextStyle(
                                  fontSize: 11, color: AppColors.inkSoft),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              key: const ValueKey<String>('usage-daily-csv'),
                              onPressed: days.isEmpty
                                  ? null
                                  : () => _exportDaily(days),
                              icon:
                                  const Icon(Icons.download_rounded, size: 16),
                              label: const Text('Export CSV'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    AdminSectionCard(
                      title: 'Heaviest users',
                      trailing: AdminChip(
                        label: '$_days d',
                        color: AppColors.inkSoft,
                      ),
                      child: data.top.isEmpty
                          ? const Text(
                              'Nobody has spent tokens in this window.',
                              style: TextStyle(fontSize: 11.5),
                            )
                          : Column(
                              children: <Widget>[
                                for (int i = 0; i < data.top.length; i++)
                                  _TopUserRow(
                                    rank: i + 1,
                                    user: data.top[i],
                                    index: i,
                                    onTap: () =>
                                        unawaited(_showStudent(data.top[i])),
                                  ),
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    key: const ValueKey<String>(
                                        'usage-users-csv'),
                                    onPressed: () => _exportUsers(data.top),
                                    icon: const Icon(Icons.download_rounded,
                                        size: 16),
                                    label: const Text('Export CSV'),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const AdminSectionCard(
                      title: 'How this is measured',
                      child: Text(
                        'Every `explain` call inserts a row into public.ai_usage '
                        '(kind = scan | doubt, token counts). These numbers are '
                        'server-side, so they cannot be faked by a patched APK — '
                        'use them to watch cost and to spot abuse before your '
                        'Gemini quota melts.',
                        style: TextStyle(fontSize: 11, height: 1.5),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The drill-down sheet: the usage row's ledger, plus the student's profile
/// fetched by id. A failed or empty lookup just drops the profile block — the
/// sheet never becomes an error dialog.
class _StudentSheet extends StatefulWidget {
  const _StudentSheet({
    required this.user,
    required this.days,
    required this.console,
  });

  final AdminUsageUser user;
  final int days;
  final AdminConsoleService? console;

  @override
  State<_StudentSheet> createState() => _StudentSheetState();
}

class _StudentSheetState extends State<_StudentSheet> {
  bool _loading = true;
  AdminUserRow? _profile;

  @override
  void initState() {
    super.initState();
    unawaited(_loadProfile());
  }

  Future<void> _loadProfile() async {
    final AdminConsoleService? console = widget.console;
    if (console == null) {
      // Nothing to look up (no session): show the ledger straight away.
      _loading = false;
      return;
    }
    AdminUserRow? row;
    try {
      final List<AdminUserRow> rows = await console.users(
        query: widget.user.userId,
        limit: 1,
      );
      row = rows.isEmpty ? null : rows.first;
    } catch (_) {
      // Unknown / unavailable RPC, offline, not admin: the ledger still works.
      row = null;
    }
    if (!mounted) return;
    setState(() {
      _profile = row;
      _loading = false;
    });
  }

  void _copy(String text, String message) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final AdminUsageUser user = widget.user;
    final AdminUserRow? profile = _profile;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              user.label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            SelectableText(
              'ID ${user.userId}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.inkSoft,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                AdminChip(
                  label: user.isPremium ? 'Premium' : 'Free',
                  color: user.isPremium ? AppColors.mint : AppColors.inkSoft,
                  filled: user.isPremium,
                ),
                AdminChip(
                  label:
                      '${formatCompact(user.tokens)} tokens · ${widget.days} d',
                  color: AppColors.coral,
                ),
              ],
            ),
            const SizedBox(height: 14),
            // A fixed-height slot: the sheet does not jump when the profile
            // lands, and nothing shifts if it never does.
            if (_loading)
              const _ProfilePlaceholder()
            else if (profile != null)
              _ProfileBlock(
                profile: profile,
                onCopyEmail: () => _copy(profile.email, 'Email copied'),
              )
            else ...<Widget>[
              _SheetRow(
                label: 'Email',
                value: user.email.isEmpty ? 'No email on file' : user.email,
              ),
              _SheetRow(
                label: 'Class',
                value: user.classLevel.isEmpty ? '—' : user.classLevel,
              ),
              _SheetRow(
                label: 'Plan',
                value: user.isPremium ? 'AI Teacher premium' : 'Free',
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Usage · ${widget.days} days',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 6),
            _SheetRow(
                label: 'Scans', value: '${user.scans} · ${widget.days} days'),
            _SheetRow(
                label: 'Doubts', value: '${user.doubts} · ${widget.days} days'),
            _SheetRow(
              label: 'Tokens',
              value: '${formatCompact(user.tokens)} (${user.tokens} exact)',
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: () => _copy(user.userId, 'Student id copied'),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy student id'),
                ),
                if (profile == null && user.email.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _copy(user.email, 'Email copied'),
                    icon: const Icon(Icons.mail_outline_rounded, size: 16),
                    label: const Text('Copy email'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The one-line loading slot. Fixed height so the sheet above it stays put.
class _ProfilePlaceholder extends StatelessWidget {
  const _ProfilePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 34,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Text(
            'Loading profile…',
            style: TextStyle(fontSize: 11, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// The student's profile from `admin_users_page`: identity, class/board,
/// joined date, plan window, activity. Rendered above the 30-day ledger.
class _ProfileBlock extends StatelessWidget {
  const _ProfileBlock({required this.profile, required this.onCopyEmail});

  final AdminUserRow profile;
  final VoidCallback onCopyEmail;

  @override
  Widget build(BuildContext context) {
    final String classLine = <String>[profile.classLevel, profile.board]
        .where((String part) => part.trim().isNotEmpty)
        .join(' · ');
    final String planLine = <String>[
      profile.isPremium ? 'Premium' : 'Free',
      if ((profile.planId ?? '').trim().isNotEmpty) profile.planId!,
      if ((profile.planPlatform ?? '').trim().isNotEmpty) profile.planPlatform!,
      if (profile.role.trim().isNotEmpty) profile.role,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                'Profile',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
            if (profile.email.isNotEmpty)
              TextButton.icon(
                key: const ValueKey<String>('usage-profile-copy-email'),
                onPressed: onCopyEmail,
                icon: const Icon(Icons.mail_outline_rounded, size: 14),
                label: const Text(
                  'Copy email',
                  style: TextStyle(fontSize: 11),
                ),
              ),
          ],
        ),
        _SheetRow(
          label: 'Email',
          value: profile.email.isEmpty ? 'No email on file' : profile.email,
        ),
        _SheetRow(
          label: 'Class',
          value: classLine.isEmpty ? '—' : classLine,
        ),
        _SheetRow(label: 'Joined', value: formatDay(profile.createdAt)),
        _SheetRow(label: 'Plan', value: planLine),
        _SheetRow(
          label: 'Plan ends',
          value: profile.expiresAt == null
              ? 'never'
              : formatDay(profile.expiresAt),
        ),
        _SheetRow(label: 'Last active', value: formatDay(profile.lastActive)),
        _SheetRow(label: 'Pages', value: '${profile.pagesCount} saved'),
        _SheetRow(label: 'AI calls', value: '${profile.aiCalls30d} · 30 d'),
      ],
    );
  }
}

/// The heaviest-user line: rank, name, `ID`, email, tokens — tap for the full
/// drill-down sheet.
class _TopUserRow extends StatelessWidget {
  const _TopUserRow({
    required this.rank,
    required this.user,
    required this.index,
    required this.onTap,
  });

  final int rank;
  final AdminUsageUser user;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // A ListTile must sit on a Material: a coloured Container around it
      // trips the Material ink assertion in Flutter 3.50.
      child: Material(
        color: AppColors.indigo.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey<String>('usage-top-$index'),
          contentPadding: const EdgeInsets.fromLTRB(10, 2, 12, 2),
          onTap: onTap,
          leading: SizedBox(
            width: 20,
            child: Text(
              '$rank',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.inkSoft,
              ),
            ),
          ),
          title: Text(
            user.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          // Wrap, not Row: the id chip plus an email plus the token count is
          // wider than the title slot on a 360 px phone at 1.3× text, and it
          // must fold onto a second line rather than clip.
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                AdminStudentIdChip(fullId: user.userId),
                Text(
                  user.email.isEmpty ? 'No email on file' : user.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
                Text(
                  '${formatCompact(user.tokens)} tokens',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.indigo,
                  ),
                ),
                if (user.isPremium)
                  const AdminChip(label: 'PRO', color: AppColors.mint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `Label   value` line used inside the drill-down sheet.
class _SheetRow extends StatelessWidget {
  const _SheetRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, height: 1.4),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: AppColors.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _csvCell(String value) {
  final String flat = value.replaceAll('\r', ' ').replaceAll('\n', ' ');
  if (flat.contains(',') || flat.contains('"')) {
    return '"${flat.replaceAll('"', '""')}"';
  }
  return flat;
}

String _isoDay(DateTime date) {
  final String month = date.month.toString().padLeft(2, '0');
  final String day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// Daily table export: `day,scans,doubts,tokens_prompt,tokens_output,tokens,users`.
String _dailyCsv(List<AdminUsageDay> days) {
  final StringBuffer out = StringBuffer(
    'day,scans,doubts,tokens_prompt,tokens_output,tokens,users',
  );
  for (final AdminUsageDay day in days) {
    out
      ..write('\n')
      ..write(<String>[
        _isoDay(day.day),
        '${day.scans}',
        '${day.doubts}',
        '${day.tokensPrompt}',
        '${day.tokensOutput}',
        '${day.tokens}',
        '${day.users}',
      ].join(','));
  }
  return out.toString();
}

/// Top-user export:
/// `user_id,name,email,class_level,plan,scans,doubts,tokens`.
String _usersCsv(List<AdminUsageUser> users) {
  final StringBuffer out = StringBuffer(
    'user_id,name,email,class_level,plan,scans,doubts,tokens',
  );
  for (final AdminUsageUser user in users) {
    out
      ..write('\n')
      ..write(<String>[
        _csvCell(user.userId),
        _csvCell(user.label),
        _csvCell(user.email),
        _csvCell(user.classLevel),
        user.isPremium ? 'premium' : 'free',
        '${user.scans}',
        '${user.doubts}',
        '${user.tokens}',
      ].join(','));
  }
  return out.toString();
}

class _UsageStat extends StatelessWidget {
  const _UsageStat({
    required this.label,
    required this.value,
    required this.hint,
    required this.color,
  });

  final String label;
  final String value;
  final String hint;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: color),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            hint,
            maxLines: 2,
            style: const TextStyle(fontSize: 9.5, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}
