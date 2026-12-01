import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// One page of AI usage data: the dashboard counters, a per-day chart and the
/// heaviest users (cost control). Backed by `admin_dashboard`,
/// `admin_usage_daily` and `admin_usage_top_users`.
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
    setState(() => _future = _load());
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
                    for (final int option in <int>[7, 14, 30])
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
                        ],
                      ),
                    ),
                    AdminSectionCard(
                      title: 'Heaviest users',
                      child: data.top.isEmpty
                          ? const Text(
                              'Nobody has spent tokens in this window.',
                              style: TextStyle(fontSize: 11.5),
                            )
                          : Column(
                              children: <Widget>[
                                for (int i = 0; i < data.top.length; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      children: <Widget>[
                                        SizedBox(
                                          width: 18,
                                          child: Text(
                                            '${i + 1}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.inkSoft,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            data.top[i].label,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        if (data.top[i].isPremium)
                                          const AdminChip(
                                            label: 'PRO',
                                            color: AppColors.mint,
                                          ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '${formatCompact(data.top[i].tokens)} tok',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.indigo,
                                          ),
                                        ),
                                      ],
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
