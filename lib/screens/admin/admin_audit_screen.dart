import 'package:flutter/material.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// Audit tab: every admin action — premium grants/revokes, promo codes, config
/// saves — in one feed. Who did what, to whom, when
/// (`admin_audit_list`, migration `0020_admin_console_v2.sql`).
class AdminAuditScreen extends StatefulWidget {
  const AdminAuditScreen({super.key});

  @override
  State<AdminAuditScreen> createState() => _AdminAuditScreenState();
}

/// Client-side narrowing over the loaded rows (`admin_audit_list` has no
/// filter argument). Matches on the action prefix (`premium.` / `promo.` /
/// `config.`).
enum _AuditFilter { all, premium, promo, config }

extension _AuditFilterX on _AuditFilter {
  String get label => switch (this) {
        _AuditFilter.all => 'All',
        _AuditFilter.premium => 'Premium',
        _AuditFilter.promo => 'Promos',
        _AuditFilter.config => 'Config',
      };

  bool matches(AdminAuditRow row) => switch (this) {
        _AuditFilter.all => true,
        _AuditFilter.premium => row.action.startsWith('premium.'),
        _AuditFilter.promo => row.action.startsWith('promo.'),
        _AuditFilter.config => row.action.startsWith('config.'),
      };
}

const List<int> _limitOptions = <int>[30, 100, 500];

class _AdminAuditScreenState extends State<AdminAuditScreen> {
  int _limit = 30;
  _AuditFilter _filter = _AuditFilter.all;
  AdminConsoleService? _console;
  Future<List<AdminAuditRow>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Memoize: the non-demo factory mints a fresh HTTP client per call.
    _console ??= TeacherScope.of(context).admin.console();
    if (_console != null) {
      _future ??= _console!.auditLog(limit: _limit);
    }
  }

  void _reload() {
    // Block body on purpose: an arrow closure would hand the Future back to
    // setState(), which asserts on a callback that returns a Future.
    setState(() {
      _future = _console?.auditLog(limit: _limit);
    });
  }

  void _selectLimit(int limit) {
    if (limit == _limit) return;
    _limit = limit;
    _reload();
  }

  void _selectFilter(_AuditFilter filter) {
    if (filter == _filter) return;
    setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) {
    final AdminConsoleService? console = _console;
    if (console == null) {
      return const AdminNeedsSession(what: 'The audit log');
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  // Expanded + Wrap: at 360 px / 1.3× text the chips fold to a
                  // second line instead of overflowing the row.
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: <Widget>[
                        for (final int option in _limitOptions)
                          ChoiceChip(
                            label: Text('$option'),
                            selected: _limit == option,
                            onSelected: (_) => _selectLimit(option),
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
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  for (final _AuditFilter option in _AuditFilter.values)
                    ChoiceChip(
                      label: Text(option.label),
                      selected: _filter == option,
                      onSelected: (_) => _selectFilter(option),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<AdminAuditRow>>(
            future: _future,
            builder: (BuildContext context,
                AsyncSnapshot<List<AdminAuditRow>> snap) {
              if (snap.connectionState == ConnectionState.waiting &&
                  !snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final Object? error = snap.error;
              if (error != null) {
                // The server does not have admin_audit_list yet: say which
                // migration ships it instead of a generic failure.
                if (error is AdminConsoleException && error.unavailable) {
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: const <Widget>[
                      _AuditNote(
                        'Audit log needs migration '
                        '${AdminConsoleService.consoleV2MigrationFile}',
                      ),
                    ],
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: <Widget>[
                    _AuditError(message: '$error', onRetry: _reload),
                  ],
                );
              }
              final List<AdminAuditRow> rows =
                  snap.data ?? const <AdminAuditRow>[];
              final List<AdminAuditRow> shown =
                  rows.where(_filter.matches).toList(growable: false);
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
                  children: <Widget>[
                    if (shown.isEmpty)
                      _AuditNote(
                        rows.isEmpty
                            ? 'No admin actions recorded yet — grants, '
                                'revokes, promo codes and config saves will '
                                'appear here.'
                            : 'No ${_filter.label.toLowerCase()} actions in '
                                'this window.',
                      )
                    else
                      for (final AdminAuditRow row in shown)
                        _AuditRow(row: row),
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

/// What an entry without a student is about, in plain words — the chip already
/// shows the raw action (`promo.create`), so the title must not repeat it.
String _summaryOf(String action) {
  switch (action.trim()) {
    case 'premium.grant':
      return 'Premium granted';
    case 'premium.revoke':
      return 'Premium revoked';
    case 'promo.create':
      return 'Promo codes created';
    case 'promo.revoke':
      return 'Promo code revoked';
    case 'config.update':
      return 'App configuration saved';
    default:
      return action;
  }
}

/// One audit entry: a coloured chip with the action, the student it touched
/// (name + id), who did it and when, and the detail the RPC recorded.
class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.row});

  final AdminAuditRow row;

  static const Map<String, Color> _colors = <String, Color>{
    'premium.grant': AppColors.mint,
    'premium.revoke': AppColors.coral,
    'promo.create': AppColors.indigo,
    'promo.revoke': AppColors.marigold,
    'config.update': AppColors.inkSoft,
  };

  @override
  Widget build(BuildContext context) {
    final Color color = _colors[row.action] ?? AppColors.inkSoft;
    final String name = row.targetName.trim();
    final String? targetId = row.targetUserId;
    final String title = name.isNotEmpty ? name : _summaryOf(row.action);
    final DateTime? at = row.createdAt?.toLocal();
    final List<String> subtitleParts = <String>[
      if (row.actor.trim().isNotEmpty) row.actor.trim(),
      if (at != null) formatDay(at),
      if (at != null)
        '${at.hour.toString().padLeft(2, '0')}:'
            '${at.minute.toString().padLeft(2, '0')}',
    ];
    // Material (not a coloured Container) so the ListTile's ink splash has a
    // surface to paint on — Flutter 3.50 asserts on the Container variant.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: _ActionChip(action: row.action, color: color),
          title: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              // Wrap, not Row: the id chip never shrinks, so at 360 px / 1.3×
              // text it drops to a second line under a long name instead of
              // overflowing.
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              if (targetId != null && targetId.isNotEmpty)
                AdminStudentIdChip(fullId: targetId),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 2),
              Text(
                subtitleParts.join(' · '),
                style: const TextStyle(fontSize: 11.5),
              ),
              if (row.detail.trim().isNotEmpty)
                Text(
                  row.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.45,
                    color: AppColors.inkSoft,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The action, coloured by kind — mint grant, coral revoke, indigo promo
/// create, marigold promo revoke, soft grey for everything else (config).
class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.action, required this.color});

  final String action;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        action,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          fontFamily: 'monospace',
          color: color,
        ),
      ),
    );
  }
}

/// Same look as the home file's private `_EmptyNote` (it is private there):
/// a cream card for explanatory notes.
class _AuditNote extends StatelessWidget {
  const _AuditNote(this.text);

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

/// Generic failure card with retry (the unavailable case renders [_AuditNote]
/// instead).
class _AuditError extends StatelessWidget {
  const _AuditError({required this.message, required this.onRetry});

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
