import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// Plans tab: who is paying, on which platform, until when — and a one-tap
/// revoke for refunds/fraud (`admin_list_subscriptions` + `admin_set_subscription`).
class AdminSubscriptionsScreen extends StatefulWidget {
  const AdminSubscriptionsScreen({super.key});

  @override
  State<AdminSubscriptionsScreen> createState() =>
      _AdminSubscriptionsScreenState();
}

class _AdminSubscriptionsScreenState extends State<AdminSubscriptionsScreen> {
  bool _onlyActive = true;
  Future<List<AdminSubscriptionRow>>? _future;

  AdminConsoleService? get _console => TeacherScope.of(context).admin.console();

  Future<List<AdminSubscriptionRow>> _load() async {
    final AdminConsoleService? console = _console;
    if (console == null) return const <AdminSubscriptionRow>[];
    return console.subscriptions(onlyActive: _onlyActive);
  }

  void _reload() {
    setState(() => _future = _load());
  }

  Future<void> _revoke(AdminSubscriptionRow row) async {
    final AdminConsoleService? console = _console;
    if (console == null) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Revoke this plan?'),
        content: Text(
          '${row.label} loses premium immediately. Their Play purchase is NOT '
          'refunded — do that in the Play Console if needed.',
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
      await console.setSubscription(userId: row.userId, active: false);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('${row.label} is back on the free plan')),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_console == null) {
      return const AdminNeedsSession(what: 'Subscriptions');
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: <Widget>[
              // Expanded + Wrap: the two chips fold onto a second line on a
              // 360 px phone at 1.3× text instead of overflowing.
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('Active'),
                      selected: _onlyActive,
                      onSelected: (_) {
                        _onlyActive = true;
                        _reload();
                      },
                    ),
                    ChoiceChip(
                      label: const Text('All history'),
                      selected: !_onlyActive,
                      onSelected: (_) {
                        _onlyActive = false;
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
          child: AdminServerView<List<AdminSubscriptionRow>>(
            future: _future ??= _load(),
            onRetry: () async => _reload(),
            builder: (BuildContext context, List<AdminSubscriptionRow> rows) {
              final int valid =
                  rows.where((AdminSubscriptionRow r) => r.stillValid).length;
              final Map<String, int> byPlan = <String, int>{};
              final Map<String, int> byPlatform = <String, int>{};
              for (final AdminSubscriptionRow row in rows) {
                byPlan[row.planId] = (byPlan[row.planId] ?? 0) + 1;
                byPlatform[row.platform] = (byPlatform[row.platform] ?? 0) + 1;
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _MiniStat(
                            label: 'Valid now',
                            value: '$valid',
                            color: AppColors.mint,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniStat(
                            label: 'Rows shown',
                            value: '${rows.length}',
                            color: AppColors.indigo,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniStat(
                            label: 'From Play',
                            value: '${byPlatform['play'] ?? 0}',
                            color: AppColors.marigold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (byPlan.isNotEmpty)
                      AdminSectionCard(
                        title: 'Mix by plan',
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final MapEntry<String, int> entry
                                in byPlan.entries)
                              AdminChip(
                                label:
                                    '${entry.key.isEmpty ? 'unknown' : entry.key}'
                                    ' × ${entry.value}',
                                color: AppColors.plum,
                              ),
                          ],
                        ),
                      ),
                    if (rows.isEmpty)
                      const AdminSectionCard(
                        title: 'No subscriptions',
                        child: Text(
                          'Nothing here yet. Play purchases land via the '
                          'verify-purchase Edge Function; promo codes land with '
                          'platform = promo; manual grants land with '
                          'platform = manual.',
                          style: TextStyle(fontSize: 11.5, height: 1.5),
                        ),
                      )
                    else
                      for (final AdminSubscriptionRow row in rows)
                        _SubscriptionRow(
                          row: row,
                          onRevoke: row.stillValid
                              ? () => unawaited(_revoke(row))
                              : null,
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

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: color),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionRow extends StatelessWidget {
  const _SubscriptionRow({required this.row, this.onRevoke});

  final AdminSubscriptionRow row;
  final VoidCallback? onRevoke;

  @override
  Widget build(BuildContext context) {
    final bool live = row.stillValid;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: live
              ? AppColors.mint.withValues(alpha: 0.35)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        row.label,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (live)
                      const AdminChip(
                          label: 'ACTIVE', color: AppColors.mint, filled: true),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    AdminChip(
                      label: row.planId.isEmpty ? 'plan ?' : row.planId,
                      color: AppColors.indigo,
                    ),
                    AdminChip(
                      label: row.platform.isEmpty ? '—' : row.platform,
                      color: AppColors.plum,
                    ),
                    if (row.hasPurchaseToken)
                      const AdminChip(
                          label: 'Play token', color: AppColors.marigold),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  row.expiresAt == null
                      ? 'No expiry (lifetime / manual grant)'
                      : '${live ? 'Ends' : 'Ended'} ${formatDay(row.expiresAt)}',
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
          if (onRevoke != null)
            IconButton(
              tooltip: 'Revoke',
              onPressed: onRevoke,
              icon: const Icon(Icons.block_rounded,
                  size: 18, color: AppColors.coral),
            ),
        ],
      ),
    );
  }
}
