import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// Students tab: search everyone, see their plan and how much AI they use, and
/// grant / revoke premium by hand (`admin_users_page` + `admin_set_subscription`).
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  Future<List<AdminUserRow>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  AdminConsoleService? get _console => TeacherScope.of(context).admin.console();

  Future<List<AdminUserRow>> _load() async {
    final AdminConsoleService? console = _console;
    if (console == null) return const <AdminUserRow>[];
    return console.users(query: _query);
  }

  void _reload() {
    setState(() => _future = _load());
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _query = value.trim();
      _reload();
    });
  }

  Future<void> _act(
    AdminUserRow user, {
    required bool active,
    Duration? extend,
  }) async {
    final AdminConsoleService? console = _console;
    if (console == null) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await console.setSubscription(
        userId: user.id,
        active: active,
        expiresAt: active
            ? DateTime.now().add(extend ?? const Duration(days: 30))
            : null,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            active
                ? '${user.label} → premium for ${extend?.inDays ?? 30} days'
                : '${user.label} → back on the free plan',
          ),
        ),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _openSheet(AdminUserRow user) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  user.label,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'ID ${user.id}',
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
                      color:
                          user.isPremium ? AppColors.mint : AppColors.inkSoft,
                      filled: user.isPremium,
                    ),
                    if ((user.planId ?? '').isNotEmpty)
                      AdminChip(label: '${user.planId}'),
                    if ((user.planPlatform ?? '').isNotEmpty)
                      AdminChip(
                          label: '${user.planPlatform}', color: AppColors.plum),
                    AdminChip(
                      label: '${user.pagesCount} pages',
                      color: AppColors.indigo,
                    ),
                    AdminChip(
                      label: '${user.aiCalls30d} AI calls / 30d',
                      color: AppColors.marigold,
                    ),
                    AdminChip(
                      label: '${formatCompact(user.tokens30d)} tokens / 30d',
                      color: AppColors.coral,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.event_available_rounded),
                  title: Text(
                    'Plan ends: ${user.expiresAt == null ? 'never' : formatDay(user.expiresAt)}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  subtitle: Text(
                    'Last AI activity: ${formatDay(user.lastActive)}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  onPressed: () async {
                    await _act(user, active: true);
                    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                  },
                  icon: const Icon(Icons.workspace_premium_rounded),
                  label: const Text('Grant 30 days premium'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await _act(user,
                        active: true, extend: const Duration(days: 365));
                    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                  },
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: const Text('Grant 1 year premium'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    await _act(user, active: false);
                    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                  },
                  icon: const Icon(Icons.block_rounded),
                  label: const Text('Revoke premium'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    final ScaffoldMessengerState messenger =
                        ScaffoldMessenger.of(context);
                    final NavigatorState navigator = Navigator.of(sheetContext);
                    await Clipboard.setData(ClipboardData(text: user.id));
                    if (!sheetContext.mounted) return;
                    navigator.pop();
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Student id copied')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copy student id'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_console == null) {
      return const AdminNeedsSession(what: 'The student list');
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: TextField(
            controller: _search,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search name, class or id',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _search.clear();
                        _query = '';
                        _reload();
                      },
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        Expanded(
          child: AdminServerView<List<AdminUserRow>>(
            future: _future ??= _load(),
            onRetry: () async => _reload(),
            builder: (BuildContext context, List<AdminUserRow> users) {
              if (users.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: const <Widget>[
                    AdminSectionCard(
                      title: 'No students yet',
                      child: Text(
                        'Everyone who opens the app gets a profile row '
                        '(anonymous sign-in included), so this list fills up as '
                        'soon as the Supabase project is live.',
                        style: TextStyle(fontSize: 11.5, height: 1.5),
                      ),
                    ),
                  ],
                );
              }
              final int premium =
                  users.where((AdminUserRow u) => u.isPremium).length;
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: users.length + 1,
                  itemBuilder: (BuildContext context, int index) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: <Widget>[
                            AdminChip(
                                label: '${users.length} students',
                                filled: true),
                            const SizedBox(width: 6),
                            AdminChip(
                              label: '$premium premium',
                              color: AppColors.mint,
                            ),
                            const Spacer(),
                            // Flexible, not bare: at 360 px / 1.3× text the
                            // hint yields before the chips do.
                            const Flexible(
                              child: Text(
                                'Tap a student',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 10.5, color: AppColors.inkSoft),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    final AdminUserRow user = users[index - 1];
                    return _UserRow(
                      user: user,
                      onTap: () => unawaited(_openSheet(user)),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.onTap});

  final AdminUserRow user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String initial =
        user.label.trim().isEmpty ? '?' : user.label.trim()[0].toUpperCase();
    // Material (not a coloured Container) so the ListTile's ink splash has a
    // surface to paint on — Flutter 3.50 asserts on the Container variant.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: user.isPremium
                ? AppColors.mint.withValues(alpha: 0.18)
                : AppColors.indigo.withValues(alpha: 0.1),
            child: Text(
              initial,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: user.isPremium ? AppColors.mint : AppColors.indigo,
              ),
            ),
          ),
          title: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  user.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 6),
              AdminStudentIdChip(fullId: user.id),
              const SizedBox(width: 6),
              if (user.isPremium)
                const AdminChip(
                  label: 'PRO',
                  color: AppColors.mint,
                  filled: true,
                ),
            ],
          ),
          subtitle: Text(
            <String>[
              if (user.email.trim().isNotEmpty) user.email,
              if (user.classLevel.trim().isNotEmpty) user.classLevel,
              '${user.pagesCount} pages',
              '${user.aiCalls30d} AI calls',
              '${formatCompact(user.tokens30d)} tokens',
              'joined ${formatDay(user.createdAt)}',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11),
          ),
          trailing: const Icon(Icons.chevron_right_rounded, size: 20),
        ),
      ),
    );
  }
}
