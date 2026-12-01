import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// Plans tab: who is paying, on which platform, until when — and a one-tap
/// revoke for refunds/fraud (`admin_list_subscriptions` + `admin_set_subscription`).
///
/// Every row is identifiable at a glance: name + `ID 3F9C1E2A` chip, the email
/// from `auth.users`, and a platform chip (Play / Promo / Manual). A lapsed row
/// keeps its place and says **EXPIRED** instead of vanishing — which is exactly
/// the row support gets asked about.
///
/// One fetch, then a *client-side* expiry preset (docs §8 item 3): the six
/// chips below filter the same 200 rows, so switching costs no RPC and the CSV
/// export always writes what the owner is looking at.
class AdminSubscriptionsScreen extends StatefulWidget {
  const AdminSubscriptionsScreen({super.key});

  @override
  State<AdminSubscriptionsScreen> createState() =>
      _AdminSubscriptionsScreenState();
}

class _AdminSubscriptionsScreenState extends State<AdminSubscriptionsScreen> {
  PlanPreset _preset = PlanPreset.validNow;
  Future<List<AdminSubscriptionRow>>? _future;

  /// The rows currently on screen: what *Export CSV* writes out.
  List<AdminSubscriptionRow> _rows = const <AdminSubscriptionRow>[];

  AdminConsoleService? get _console => TeacherScope.of(context).admin.console();

  /// Always the whole window — the presets are a client-side lens, so tapping
  /// one never pays for another round-trip.
  Future<List<AdminSubscriptionRow>> _load() async {
    final AdminConsoleService? console = _console;
    if (console == null) return const <AdminSubscriptionRow>[];
    return console.subscriptions(onlyActive: false, limit: 200);
  }

  void _reload() {
    // Work first, then a *synchronous* state update: a setState callback that
    // returns a Future throws in debug builds.
    final Future<List<AdminSubscriptionRow>> next = _load();
    setState(() {
      _future = next;
    });
  }

  void _copied(String shortId) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Full student id copied ($shortId)')),
    );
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

  /// Pushes the plan out by 30 days from whichever is later: today or the
  /// current expiry (so extending twice never shortens anything).
  Future<void> _extend(AdminSubscriptionRow row) async {
    final AdminConsoleService? console = _console;
    if (console == null) return;
    final DateTime now = DateTime.now();
    final DateTime from = row.expiresAt != null && row.expiresAt!.isAfter(now)
        ? row.expiresAt!
        : now;
    final DateTime target = from.add(const Duration(days: 30));
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Extend by 30 days?'),
        content: Text(
          '${row.label} (${row.studentId}) gets premium until '
          '${formatDay(target)} — '
          '${row.expiresAt == null ? 'no expiry today' : 'currently ends ${formatDay(row.expiresAt)}'}.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Extend 30d'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await console.setSubscription(
        userId: row.userId,
        active: true,
        expiresAt: target,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('${row.label} now valid until ${formatDay(target)}'),
        ),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  /// Clipboard + a selectable preview: no share sheet, no file pickers, works
  /// the same on the web preview and on a phone.
  Future<void> _export(List<AdminSubscriptionRow> rows) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (rows.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Nothing to export yet.')),
      );
      return;
    }
    final String csv = _subscriptionsCsv(rows);
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('Subscriptions CSV · ${rows.length} rows'),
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
              // Expanded + Wrap: six chips fold onto extra lines on a 360 px
              // phone at 1.3× text instead of overflowing.
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final PlanPreset preset in PlanPreset.values)
                      ChoiceChip(
                        key: ValueKey<String>('plans-preset-${preset.name}'),
                        label: Text(preset.label),
                        selected: _preset == preset,
                        onSelected: (_) {
                          setState(() {
                            _preset = preset;
                          });
                        },
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Export CSV',
                onPressed: () => unawaited(_export(_rows)),
                icon: const Icon(Icons.download_rounded, size: 20),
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
              final List<AdminSubscriptionRow> visible =
                  applyPlanPreset(rows, _preset, DateTime.now());
              _rows = visible;
              final int valid = visible
                  .where((AdminSubscriptionRow r) => r.stillValid)
                  .length;
              final int expired = visible.length - valid;
              final Map<String, int> byPlan = <String, int>{};
              final Map<String, int> byPlatform = <String, int>{};
              for (final AdminSubscriptionRow row in visible) {
                byPlan[row.planId] = (byPlan[row.planId] ?? 0) + 1;
                byPlatform[row.platform] = (byPlatform[row.platform] ?? 0) + 1;
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: <Widget>[
                    // Wrap, not Row: four stats fold onto two lines on a
                    // narrow phone instead of overflowing.
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        _MiniStat(
                          label: 'Valid now',
                          value: '$valid',
                          color: AppColors.mint,
                        ),
                        _MiniStat(
                          label: 'Expired',
                          value: '$expired',
                          color: AppColors.coral,
                        ),
                        _MiniStat(
                          label: 'From Play',
                          value: '${byPlatform['play'] ?? 0}',
                          color: AppColors.marigold,
                        ),
                        _MiniStat(
                          label: 'Rows shown',
                          value: '${visible.length}',
                          color: AppColors.indigo,
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${_preset.label} · ${visible.length} of '
                        '${rows.length} plans in the window.',
                        style: const TextStyle(
                            fontSize: 10.5, color: AppColors.inkSoft),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: const ValueKey<String>('plans-export-csv'),
                        onPressed: () => unawaited(_export(visible)),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Export CSV'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (byPlan.isNotEmpty)
                      AdminSectionCard(
                        title: 'Mix by plan & platform',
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
                            for (final MapEntry<String, int> entry
                                in byPlatform.entries)
                              AdminChip(
                                label: '${_platformLabel(entry.key)}'
                                    ' × ${entry.value}',
                                color: _platformColor(entry.key),
                              ),
                          ],
                        ),
                      ),
                    if (visible.isEmpty)
                      AdminSectionCard(
                        title: 'Nothing under ${_preset.label}',
                        child: Text(
                          _preset.emptyText,
                          style: const TextStyle(fontSize: 11.5, height: 1.5),
                        ),
                      )
                    else
                      for (final AdminSubscriptionRow row in visible)
                        _SubscriptionRow(
                          row: row,
                          onCopied: () => _copied(row.studentId),
                          onExtend: () => unawaited(_extend(row)),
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

/// The Plans tab's expiry presets (docs §8 item 3). Public **only** so the
/// widget test can drive every branch with fixture rows; the screen keeps the
/// selection in a plain field.
enum PlanPreset {
  validNow('Valid now'),
  expiring7('Expiring ≤ 7 d'),
  expiring30('Expiring ≤ 30 d'),
  expired('Expired'),
  noExpiry('No expiry'),
  all('All');

  const PlanPreset(this.label);

  final String label;

  /// What the empty state says — it names the preset, so an empty list is an
  /// answer ("nothing expires this week") and not a broken screen.
  String get emptyText {
    switch (this) {
      case PlanPreset.validNow:
        return 'No plan is valid right now. Check Expired and All.';
      case PlanPreset.expiring7:
        return 'Nothing expires in the next 7 days.';
      case PlanPreset.expiring30:
        return 'Nothing expires in the next 30 days.';
      case PlanPreset.expired:
        return 'Nothing has expired. Every plan in the window is still valid.';
      case PlanPreset.noExpiry:
        return 'No lifetime or manual grants without an end date.';
      case PlanPreset.all:
        return 'Nothing here yet. Play purchases land via the verify-purchase '
            'Edge Function; promo codes land with platform = promo; manual '
            'grants land with platform = manual.';
    }
  }
}

/// Pure, side-effect-free filter: (rows, preset, now) → the rows the owner
/// asked to see. Kept out of the widget so the boundary cases (expires in 3
/// days, in 20 days, yesterday, never) are testable without a server.
List<AdminSubscriptionRow> applyPlanPreset(
  List<AdminSubscriptionRow> rows,
  PlanPreset preset,
  DateTime now,
) {
  bool expiringWithin(AdminSubscriptionRow row, int days) {
    final DateTime? ends = row.expiresAt;
    return row.stillValid &&
        ends != null &&
        !ends.isAfter(now.add(Duration(days: days)));
  }

  switch (preset) {
    case PlanPreset.validNow:
      return rows
          .where((AdminSubscriptionRow r) => r.stillValid)
          .toList(growable: false);
    case PlanPreset.expiring7:
      return rows
          .where((AdminSubscriptionRow r) => expiringWithin(r, 7))
          .toList(growable: false);
    case PlanPreset.expiring30:
      return rows
          .where((AdminSubscriptionRow r) => expiringWithin(r, 30))
          .toList(growable: false);
    case PlanPreset.expired:
      return rows
          .where(
              (AdminSubscriptionRow r) => !r.stillValid && r.expiresAt != null)
          .toList(growable: false);
    case PlanPreset.noExpiry:
      return rows
          .where((AdminSubscriptionRow r) => r.expiresAt == null && r.isActive)
          .toList(growable: false);
    case PlanPreset.all:
      return List<AdminSubscriptionRow>.of(rows, growable: false);
  }
}

/// `play` → `Play`, `promo` → `Promo`, `manual` → `Manual`.
String _platformLabel(String platform) {
  switch (platform.trim().toLowerCase()) {
    case 'play':
      return 'Play';
    case 'promo':
      return 'Promo';
    case 'manual':
      return 'Manual';
    case '':
      return 'Unknown';
    default:
      final String p = platform.trim();
      return '${p[0].toUpperCase()}${p.substring(1)}';
  }
}

Color _platformColor(String platform) {
  switch (platform.trim().toLowerCase()) {
    case 'play':
      return AppColors.marigold;
    case 'promo':
      return AppColors.plum;
    case 'manual':
      return AppColors.indigo;
    default:
      return AppColors.inkSoft;
  }
}

/// One CSV cell: commas, quotes and newlines would break the columns, so they
/// are quoted/escaped the way spreadsheets expect.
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

/// The export format support/accounting asked for:
/// `user_id,name,email,plan_id,platform,is_active,expires_at`.
String _subscriptionsCsv(List<AdminSubscriptionRow> rows) {
  final StringBuffer out = StringBuffer(
    'user_id,name,email,plan_id,platform,is_active,expires_at',
  );
  for (final AdminSubscriptionRow row in rows) {
    out
      ..write('\n')
      ..write(<String>[
        _csvCell(row.userId),
        _csvCell(row.label),
        _csvCell(row.email),
        _csvCell(row.planId),
        _csvCell(row.platform),
        row.stillValid ? 'true' : 'false',
        row.expiresAt == null ? '' : _isoDay(row.expiresAt!),
      ].join(','));
  }
  return out.toString();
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
      width: 104,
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
  const _SubscriptionRow({
    required this.row,
    this.onRevoke,
    this.onExtend,
    this.onCopied,
  });

  final AdminSubscriptionRow row;
  final VoidCallback? onRevoke;
  final VoidCallback? onExtend;
  final VoidCallback? onCopied;

  @override
  Widget build(BuildContext context) {
    final bool live = row.stillValid;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // A ListTile must sit on a Material: a coloured Container around it
      // trips the Material ink assertion in Flutter 3.50.
      child: Material(
        color: live
            ? Theme.of(context).colorScheme.surface
            : AppColors.coral.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          title: Row(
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
              AdminStudentIdChip(fullId: row.userId, onCopied: onCopied),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 5),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  AdminChip(
                    label: live ? 'ACTIVE' : 'EXPIRED',
                    color: live ? AppColors.mint : AppColors.coral,
                    filled: !live,
                  ),
                  AdminChip(
                    label: _platformLabel(row.platform),
                    color: _platformColor(row.platform),
                  ),
                  AdminChip(
                    label: row.planId.isEmpty ? 'plan ?' : row.planId,
                    color: AppColors.indigo,
                  ),
                  if (row.hasPurchaseToken)
                    const AdminChip(
                        label: 'Play token', color: AppColors.marigold),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                row.email.isEmpty ? 'No email on file' : row.email,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 2),
              Text(
                row.expiresAt == null
                    ? 'No expiry (lifetime / manual grant)'
                    : '${live ? 'Ends' : 'Ended'} ${formatDay(row.expiresAt)}',
                style: const TextStyle(fontSize: 11, color: AppColors.inkSoft),
              ),
            ],
          ),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                tooltip: 'Extend 30d',
                visualDensity: VisualDensity.compact,
                constraints:
                    const BoxConstraints.tightFor(width: 34, height: 34),
                padding: EdgeInsets.zero,
                onPressed: onExtend,
                icon: const Icon(Icons.update_rounded,
                    size: 18, color: AppColors.indigo),
              ),
              if (onRevoke != null)
                IconButton(
                  tooltip: 'Revoke',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  padding: EdgeInsets.zero,
                  onPressed: onRevoke,
                  icon: const Icon(Icons.block_rounded,
                      size: 18, color: AppColors.coral),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
