import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_console_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';

/// Students tab: search everyone, filter and sort them, see their plan and how
/// much AI they use, and grant / revoke premium by hand
/// (`admin_users_page` + `admin_set_subscription`).
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key, this.pageSize = defaultPageSize});

  /// Rows fetched per `admin_users_page` call; "Load more" asks for the next
  /// page at `offset = rows fetched so far`.
  static const int defaultPageSize = 50;

  final int pageSize;

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

/// "Joined in the last seven days" — the `New 7d` chip.
const Duration _newWindow = Duration(days: 7);

/// Client-side filters over the rows already loaded. `admin_users_page` has no
/// filter argument, so these narrow what is on the device; "Load more" keeps
/// fetching unfiltered pages.
enum _UserFilter { all, premium, free, new7d }

extension _UserFilterX on _UserFilter {
  String get label => switch (this) {
        _UserFilter.all => 'All',
        _UserFilter.premium => 'Premium',
        _UserFilter.free => 'Free',
        _UserFilter.new7d => 'New 7d',
      };

  bool matches(AdminUserRow user, DateTime now) {
    switch (this) {
      case _UserFilter.all:
        return true;
      case _UserFilter.premium:
        return user.isPremium;
      case _UserFilter.free:
        return !user.isPremium;
      case _UserFilter.new7d:
        final DateTime? created = user.createdAt;
        return created != null && now.difference(created) < _newWindow;
    }
  }
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  _UserFilter _filter = _UserFilter.all;
  String _sort = AdminUserSort.newest;
  Future<List<AdminUserRow>>? _future;

  /// Pages 2…n, appended by "Load more" (page one lives in [_future], so the
  /// `AdminServerView` keeps its spinner / error / retry handling).
  List<AdminUserRow> _more = const <AdminUserRow>[];

  /// Page one as last resolved — the pinned filter chips count it even while
  /// a reload is in flight.
  List<AdminUserRow> _firstPage = const <AdminUserRow>[];
  int _lastPageSize = 0;
  bool _loadingMore = false;

  /// Bumped on every reload so a "Load more" still in flight when the query,
  /// sort or page changed is dropped instead of appended to the new list.
  int _generation = 0;

  /// Bulk selection (batch 2): rows become checkboxes, the filter row is
  /// replaced by a header and a bottom bar offers "Grant 30 days" / "Revoke
  /// premium" for every ticked student. `_selectedRows` keeps the row each
  /// ticked id was found on, so a search that narrows the loaded list never
  /// silently drops a ticked student from the confirm dialog or the run.
  bool _selecting = false;
  final Set<String> _selectedIds = <String>{};
  final Map<String, AdminUserRow> _selectedRows = <String, AdminUserRow>{};
  bool _busy = false;
  int _bulkDone = 0;
  int _bulkTotal = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _fetchFirstPage();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  AdminConsoleService? get _console => TeacherScope.of(context).admin.console();

  int get _loaded => _firstPage.length + _more.length;

  /// The server may hold another page when the last one came back full.
  bool get _hasMore => widget.pageSize > 0 && _lastPageSize == widget.pageSize;

  Future<List<AdminUserRow>> _fetchFirstPage() async {
    final AdminConsoleService? console = _console;
    if (console == null) return const <AdminUserRow>[];
    final int generation = _generation;
    final List<AdminUserRow> page = await console.users(
      query: _query,
      limit: widget.pageSize,
      offset: 0,
      sort: _sort,
    );
    if (generation == _generation) {
      _firstPage = page;
      _lastPageSize = page.length;
      // The pinned filter chips count page one but live outside the
      // FutureBuilder, so re-render this state once the page has landed.
      if (mounted) setState(() {});
    }
    return page;
  }

  /// Back to page one: a new query, a new sort, a refresh or after a grant.
  void _reload() {
    setState(() {
      _generation++;
      _more = const <AdminUserRow>[];
      _loadingMore = false;
      _future = _fetchFirstPage();
    });
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _query = value.trim();
      _reload();
    });
  }

  void _submitSearch(String value) {
    _debounce?.cancel();
    _query = value.trim();
    _reload();
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    _query = '';
    _reload();
  }

  void _selectFilter(_UserFilter filter) {
    if (filter == _filter) return;
    setState(() => _filter = filter);
  }

  /// `users(sort:)` — `AdminUserSort.newest` is the server default, so the
  /// service only sends `p_sort` for the other two (a project that has not
  /// taken the `p_sort` overload keeps working for the default order).
  void _selectSort(String sort) {
    if (sort == _sort) return;
    _sort = sort;
    _reload();
  }

  Future<void> _loadMore() async {
    final AdminConsoleService? console = _console;
    if (console == null || _loadingMore || !_hasMore) return;
    final int generation = _generation;
    final String query = _query;
    final String sort = _sort;
    final int offset = _loaded;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _loadingMore = true);
    try {
      final List<AdminUserRow> page = await console.users(
        query: query,
        limit: widget.pageSize,
        offset: offset,
        sort: sort,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _more = <AdminUserRow>[..._more, ...page];
        _lastPageSize = page.length;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Could not load more students: $error')),
      );
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _act(
    AdminUserRow user, {
    required bool active,
    DateTime? expiresAt,
  }) async {
    final AdminConsoleService? console = _console;
    if (console == null) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await console.setSubscription(
        userId: user.id,
        active: active,
        expiresAt: active ? expiresAt : null,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            active
                ? '${user.label} → premium until ${formatDay(expiresAt)}'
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

  void _copied(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSheet(AdminUserRow user) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => _StudentSheet(
        user: user,
        act: ({required bool active, DateTime? expiresAt}) =>
            _act(user, active: active, expiresAt: expiresAt),
        onCopied: _copied,
      ),
    );
  }

  // ── Bulk selection ─────────────────────────────────────────────────────

  /// Long-press on a row enters selection mode with that row ticked; the
  /// Select icon enters it with nothing ticked yet.
  void _startSelecting([AdminUserRow? user]) {
    setState(() {
      _selecting = true;
      if (user != null) _tick(user);
    });
  }

  void _tick(AdminUserRow user) {
    _selectedIds.add(user.id);
    _selectedRows[user.id] = user;
  }

  void _clearSelection() {
    _selectedIds.clear();
    _selectedRows.clear();
  }

  /// "Done" leaves selection mode and forgets the ticks.
  void _stopSelecting() {
    setState(() {
      _selecting = false;
      _clearSelection();
    });
  }

  /// Row tap while selecting. Ignored mid-run so the list the run is working
  /// through stays the list the admin confirmed.
  void _toggleSelected(AdminUserRow user) {
    if (_busy) return;
    setState(() {
      if (!_selectedIds.remove(user.id)) _tick(user);
    });
  }

  /// Every loaded row, whatever the current filter hides — that is what
  /// "All loaded" promises.
  void _selectAllLoaded() {
    setState(() {
      for (final AdminUserRow user in <AdminUserRow>[..._firstPage, ..._more]) {
        _tick(user);
      }
    });
  }

  void _selectNone() => setState(_clearSelection);

  bool get _allLoadedSelected {
    final List<AdminUserRow> rows = <AdminUserRow>[..._firstPage, ..._more];
    return rows.isNotEmpty &&
        rows.every((AdminUserRow user) => _selectedIds.contains(user.id));
  }

  /// The ticked students in list order, as they were when ticked.
  List<AdminUserRow> get _selectedUsers => _selectedRows.values.toList();

  Future<void> _confirmBulk({required bool active}) async {
    final List<AdminUserRow> users = _selectedUsers;
    if (users.isEmpty || _busy) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => _BulkConfirmDialog(
        active: active,
        users: users,
        onCopied: () => _copied('Student id copied'),
      ),
    );
    if (ok != true || !mounted) return;
    await _runBulk(active: active);
  }

  /// One `setSubscription` per student, in order — never `Future.wait`, so a
  /// real server sees a polite, sequential stream. A row that fails is
  /// collected and the run carries on; the bar's progress label follows.
  Future<void> _runBulk({required bool active}) async {
    final AdminConsoleService? console = _console;
    if (console == null || _busy) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final List<AdminUserRow> users = _selectedUsers;
    final DateTime now = DateTime.now();
    final List<String> failed = <String>[];
    int done = 0;
    setState(() {
      _busy = true;
      _bulkDone = 0;
      _bulkTotal = users.length;
    });
    for (final AdminUserRow user in users) {
      final DateTime expiresAt =
          _grantBase(now, user.expiresAt).add(const Duration(days: 30));
      try {
        await console.setSubscription(
          userId: user.id,
          active: active,
          expiresAt: active ? expiresAt : null,
        );
        done++;
      } catch (_) {
        failed.add(user.label);
      }
      if (!mounted) return;
      setState(() => _bulkDone = done + failed.length);
    }
    if (!mounted) return;
    // A finished run leaves selection mode, as "Done" would.
    setState(() {
      _busy = false;
      _selecting = false;
      _clearSelection();
    });
    _reload();
    final String verb = active ? 'Premium granted to' : 'Premium revoked from';
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failed.isEmpty
              ? '$verb $done ${done == 1 ? 'student' : 'students'}'
              : '$verb $done of ${users.length} students · '
                  '${failed.length} failed: ${failed.take(3).join(', ')}'
                  '${failed.length > 3 ? '…' : ''}',
        ),
      ),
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
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: _onSearchChanged,
                  onSubmitted: _submitSearch,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search name, email, class or id',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: _clearSearch,
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // The sort menu reloads page one; it and the Select entry
              // point step aside while the header owns the row below.
              if (!_selecting) ...<Widget>[
                _SortMenu(value: _sort, onChanged: _selectSort),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Select',
                  // The rounded-family empty checkbox — there is no
                  // `check_box_outlined_rounded` in `Icons`.
                  icon: const Icon(Icons.check_box_outline_blank_rounded),
                  onPressed: () => _startSelecting(),
                ),
              ],
            ],
          ),
        ),
        // Pinned above the list, so the filters stay reachable while a long
        // list scrolls under them. Selection mode swaps them for its header.
        if (_selecting)
          _SelectionHeader(
            count: _selectedIds.length,
            loaded: _loaded,
            allLoaded: _allLoadedSelected,
            onToggleAll: () =>
                _allLoadedSelected ? _selectNone() : _selectAllLoaded(),
            onDone: _stopSelecting,
          )
        else
          _FilterChips(
            filter: _filter,
            counts: _countBy(<AdminUserRow>[..._firstPage, ..._more]),
            onSelected: _selectFilter,
          ),
        Expanded(
          child: AdminServerView<List<AdminUserRow>>(
            future: _future ??= _fetchFirstPage(),
            onRetry: () async => _reload(),
            builder: (BuildContext context, List<AdminUserRow> firstPage) =>
                _list(firstPage),
          ),
        ),
        if (_selecting && _selectedIds.isNotEmpty)
          _BulkActionBar(
            busy: _busy,
            done: _bulkDone,
            total: _bulkTotal,
            onGrant: () => unawaited(_confirmBulk(active: true)),
            onRevoke: () => unawaited(_confirmBulk(active: false)),
          ),
      ],
    );
  }

  /// How many loaded students each chip would show.
  Map<_UserFilter, int> _countBy(List<AdminUserRow> rows) {
    final DateTime now = DateTime.now();
    final Map<_UserFilter, int> counts = <_UserFilter, int>{
      for (final _UserFilter f in _UserFilter.values) f: 0,
    };
    for (final AdminUserRow user in rows) {
      for (final _UserFilter f in _UserFilter.values) {
        if (f.matches(user, now)) counts.update(f, (int n) => n + 1);
      }
    }
    return counts;
  }

  Widget _list(List<AdminUserRow> firstPage) {
    final List<AdminUserRow> rows = <AdminUserRow>[...firstPage, ..._more];
    final DateTime now = DateTime.now();
    final List<AdminUserRow> shown = rows
        .where((AdminUserRow user) => _filter.matches(user, now))
        .toList(growable: false);
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
        itemCount: shown.length + 1,
        itemBuilder: (BuildContext context, int index) {
          if (index < shown.length) {
            final AdminUserRow user = shown[index];
            return _UserRow(
              user: user,
              selecting: _selecting,
              selected: _selectedIds.contains(user.id),
              onTap: _selecting
                  ? () => _toggleSelected(user)
                  : () => unawaited(_openSheet(user)),
              onLongPress: _selecting ? null : () => _startSelecting(user),
              onCopied: () => _copied('Student id copied'),
            );
          }
          return _footer(loaded: rows.length, shown: shown.length);
        },
      ),
    );
  }

  /// Last list item: the empty states, then "Load more" while the server may
  /// hold another page.
  Widget _footer({required int loaded, required int shown}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (loaded == 0)
          AdminSectionCard(
            title:
                _query.isEmpty ? 'No students yet' : 'No matches for “$_query”',
            child: Text(
              _query.isEmpty
                  ? 'Everyone who opens the app gets a profile row '
                      '(anonymous sign-in included), so this list fills up as '
                      'soon as the Supabase project is live.'
                  : 'Search covers name, email, class and the id prefix '
                      '(for example 3F9C1E2A). Try a shorter query.',
              style: const TextStyle(fontSize: 11.5, height: 1.5),
            ),
          )
        else if (shown == 0)
          AdminSectionCard(
            title: 'No ${_filter.label.toLowerCase()} students',
            trailing: TextButton(
              onPressed: () => _selectFilter(_UserFilter.all),
              child: const Text('Show all'),
            ),
            child: Text(
              'None of the $loaded loaded students matches this filter'
              '${_hasMore ? ' — Load more may find some.' : '.'}',
              style: const TextStyle(fontSize: 11.5, height: 1.5),
            ),
          ),
        if (_hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Center(
              child: _loadingMore
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : OutlinedButton.icon(
                      onPressed: () => unawaited(_loadMore()),
                      icon: const Icon(Icons.expand_more_rounded, size: 18),
                      label: const Text('Load more'),
                    ),
            ),
          ),
      ],
    );
  }
}

/// All / Premium / Free / New 7d, each with its live count.
class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.filter,
    required this.counts,
    required this.onSelected,
  });

  final _UserFilter filter;
  final Map<_UserFilter, int> counts;
  final ValueChanged<_UserFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    // Scrolls sideways: with four counted chips the row outgrows a 360 px
    // phone at 1.3× text, and a clipped, scrollable row beats an overflow.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: <Widget>[
          for (final _UserFilter f in _UserFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text('${f.label} · ${counts[f] ?? 0}'),
                selected: f == filter,
                onSelected: (_) => onSelected(f),
              ),
            ),
        ],
      ),
    );
  }
}

/// Newest / Most AI (30d) / Name — one of [AdminUserSort.values].
class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static const List<(String, String)> _options = <(String, String)>[
    (AdminUserSort.newest, 'Newest'),
    (AdminUserSort.ai30d, 'Most AI (30d)'),
    (AdminUserSort.name, 'Name'),
  ];

  static String _labelOf(String sort) {
    for (final (String key, String label) in _options) {
      if (key == sort) return label;
    }
    return _options.first.$2;
  }

  @override
  Widget build(BuildContext context) {
    const Color tint = AppColors.indigo;
    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tint.withValues(alpha: 0.35)),
      ),
      // Transparent Material so the InkWell's splash is clipped to the pill.
      child: PopupMenuButton<String>(
        tooltip: 'Sort students',
        initialValue: value,
        position: PopupMenuPosition.under,
        padding: EdgeInsets.zero,
        onSelected: onChanged,
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          for (final (String key, String label) in _options)
            PopupMenuItem<String>(
              value: key,
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 20,
                    child: key == value
                        ? const Icon(Icons.check_rounded, size: 16, color: tint)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          key == value ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.sort_rounded, size: 16, color: tint),
              const SizedBox(width: 4),
              Text(
                _labelOf(value),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: tint,
                ),
              ),
              const Icon(Icons.arrow_drop_down_rounded, size: 18, color: tint),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({
    required this.user,
    required this.onTap,
    required this.onCopied,
    this.selecting = false,
    this.selected = false,
    this.onLongPress,
  });

  final AdminUserRow user;
  final VoidCallback onTap;
  final VoidCallback onCopied;

  /// Selection mode: the avatar gives way to a checkbox, a tap toggles
  /// instead of opening the sheet, and the long-press is ignored.
  final bool selecting;
  final bool selected;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final String name = user.label.trim();
    final String initial = name.isEmpty ? '?' : name[0].toUpperCase();
    final String email = user.email.trim();
    final String classLevel = user.classLevel.trim();
    final String board = user.board.trim();
    // Material (not a coloured Container) so the ListTile's ink splash has a
    // surface to paint on — Flutter 3.50 asserts on the Container variant.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? AppColors.indigo.withValues(alpha: 0.06)
            : Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          onLongPress: onLongPress,
          leading: selecting
              // The whole row toggles; the checkbox is its visual state, so
              // its own tap target does exactly what a row tap does.
              ? Checkbox(value: selected, onChanged: (_) => onTap())
              : CircleAvatar(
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
          title: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              // Wrap, not Row: the id chip and PRO never shrink, so at 360 px
              // / 1.3× text they alone can outgrow the title — then they drop
              // to a second line under the (one-line, ellipsized) name instead
              // of overflowing. On a phone the three sit on one line.
              Text(
                user.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              AdminStudentIdChip(fullId: user.id, onCopied: onCopied),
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
              if (email.isNotEmpty) email,
              if (classLevel.isNotEmpty) classLevel,
              if (board.isNotEmpty) board,
              '${user.pagesCount} pages',
              '${user.aiCalls30d} AI calls',
              '${formatCompact(user.tokens30d)} tokens',
              'joined ${formatDay(user.createdAt)}',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11),
          ),
          trailing: selecting
              ? null
              : const Icon(Icons.chevron_right_rounded, size: 20),
        ),
      ),
    );
  }
}

/// The full record: identity (name, id, email, role, class, board), usage,
/// plan, then the grant / revoke actions with a custom expiry.
class _StudentSheet extends StatefulWidget {
  const _StudentSheet({
    required this.user,
    required this.act,
    required this.onCopied,
  });

  final AdminUserRow user;

  /// Applies a grant / revoke through the tab, which reloads the list and
  /// shows the outcome.
  final Future<void> Function({required bool active, DateTime? expiresAt}) act;

  /// Snackbars live on the tab's scaffold, underneath the sheet.
  final ValueChanged<String> onCopied;

  @override
  State<_StudentSheet> createState() => _StudentSheetState();
}

class _StudentSheetState extends State<_StudentSheet> {
  static const List<int> _dayChoices = <int>[7, 30, 90, 365];

  int _days = 30;
  DateTime? _customDate;
  bool _busy = false;

  AdminUserRow get _user => widget.user;

  /// A grant adds to the time left while the plan is still running, otherwise
  /// to today — it never shortens a live subscription. One helper, shared
  /// with the bulk bar, so the two cannot drift.
  DateTime _base(DateTime now) => _grantBase(now, _user.expiresAt);

  DateTime _expiry(DateTime now) =>
      _customDate ?? _base(now).add(Duration(days: _days));

  String _grantLabel() => _customDate == null
      ? 'Grant premium · $_days days'
      : 'Grant premium · until ${formatDay(_customDate)}';

  DateTime _within(DateTime date, DateTime first, DateTime last) {
    if (date.isBefore(first)) return first;
    if (date.isAfter(last)) return last;
    return date;
  }

  Future<void> _pickDate() async {
    final DateTime now = DateTime.now();
    final DateTime last = now.add(const Duration(days: 365 * 10));
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _within(_expiry(now), now, last),
      firstDate: now,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    // End of that day: "until 12 Dec" keeps the whole of 12 Dec.
    setState(() {
      _customDate = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
    });
  }

  Future<void> _run({required bool active}) async {
    if (_busy) return;
    final NavigatorState navigator = Navigator.of(context);
    final DateTime expiresAt = _expiry(DateTime.now());
    setState(() => _busy = true);
    await widget.act(active: active, expiresAt: active ? expiresAt : null);
    if (mounted) navigator.pop();
  }

  Future<void> _copy(String text, String message) async {
    final NavigatorState navigator = Navigator.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    navigator.pop();
    widget.onCopied(message);
  }

  @override
  Widget build(BuildContext context) {
    final AdminUserRow user = _user;
    final DateTime now = DateTime.now();
    final DateTime expiry = _expiry(now);
    final bool isAdmin = user.role.trim().toLowerCase() == 'admin';
    final String email = user.email.trim();
    final String classLevel = user.classLevel.trim();
    final String board = user.board.trim();
    final String? planId = user.planId;
    final String? platform = user.planPlatform;
    final DateTime? current = user.expiresAt;
    final int daysLeft = current == null ? 0 : current.difference(now).inDays;
    final bool running = user.isPremium && daysLeft > 0;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  user.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                AdminStudentIdChip(
                  fullId: user.id,
                  onCopied: () => widget.onCopied('Student id copied'),
                ),
                AdminChip(
                  label: isAdmin ? 'admin' : 'student',
                  color: isAdmin ? AppColors.plum : AppColors.inkSoft,
                  filled: isAdmin,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              user.id,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.inkSoft,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              email.isEmpty ? 'No email on file' : email,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: email.isEmpty ? AppColors.inkSoft : null,
                fontWeight: email.isEmpty ? FontWeight.w500 : FontWeight.w600,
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
                if (planId != null && planId.isNotEmpty)
                  AdminChip(label: planId),
                if (platform != null && platform.isNotEmpty)
                  AdminChip(label: platform, color: AppColors.plum),
                if (classLevel.isNotEmpty)
                  AdminChip(label: classLevel, color: AppColors.sky),
                if (board.isNotEmpty)
                  AdminChip(label: board, color: AppColors.sky),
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
            const SizedBox(height: 6),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.event_available_rounded),
              title: Text(
                'Plan ends: ${current == null ? 'never' : formatDay(current)}',
                style: const TextStyle(fontSize: 12.5),
              ),
              subtitle: Text(
                'Last AI activity: ${formatDay(user.lastActive)}',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
            const Divider(height: 20),
            const Text(
              'Premium expiry',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final int days in _dayChoices)
                  ChoiceChip(
                    label: Text('$days days'),
                    selected: _customDate == null && _days == days,
                    onSelected: (_) => setState(() {
                      _days = days;
                      _customDate = null;
                    }),
                  ),
              ],
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.calendar_month_rounded),
              title: Text(
                _customDate == null
                    ? 'Until ${formatDay(expiry)}'
                    : 'Custom date · ${formatDay(_customDate)}',
                style: const TextStyle(fontSize: 12.5),
              ),
              subtitle: Text(
                running ? 'Adds to the $daysLeft days left' : 'From today',
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: TextButton(
                onPressed: _busy ? null : () => unawaited(_pickDate()),
                child: const Text('Pick date'),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : () => unawaited(_run(active: true)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.workspace_premium_rounded, size: 18),
                    const SizedBox(width: 8),
                    // Flexible, not bare: a long "until <date>" label
                    // ellipsizes instead of overflowing at 360 px / 1.3×.
                    Flexible(
                      child: Text(
                        _grantLabel(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: user.isPremium && !_busy
                    ? () => unawaited(_run(active: false))
                    : null,
                icon: const Icon(Icons.block_rounded, size: 18),
                label: const Text('Revoke premium'),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                TextButton.icon(
                  onPressed: () =>
                      unawaited(_copy(user.id, 'Student id copied')),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy id'),
                ),
                if (email.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => unawaited(_copy(email, 'Email copied')),
                    icon: const Icon(Icons.alternate_email_rounded, size: 16),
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

/// A grant adds to the time left while the plan is still running, otherwise
/// to today — it never shortens a live subscription. Shared by the sheet
/// (one student) and the bulk bar (many), so the two never drift.
DateTime _grantBase(DateTime now, DateTime? expiresAt) =>
    expiresAt != null && expiresAt.isAfter(now) ? expiresAt : now;

/// Replaces the filter chips while selecting: how many are ticked, a toggle
/// for every loaded row, and the way out.
class _SelectionHeader extends StatelessWidget {
  const _SelectionHeader({
    required this.count,
    required this.loaded,
    required this.allLoaded,
    required this.onToggleAll,
    required this.onDone,
  });

  final int count;

  /// Rows on hand — the toggle has nothing to tick until a page has landed.
  final int loaded;
  final bool allLoaded;
  final VoidCallback onToggleAll;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = Theme.of(context).textTheme.titleSmall;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              count == 0 ? 'Select students' : '$count selected',
              style: style?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          TextButton(
            onPressed: loaded == 0 ? null : onToggleAll,
            child: Text(allLoaded ? 'None' : 'All loaded'),
          ),
          TextButton(onPressed: onDone, child: const Text('Done')),
        ],
      ),
    );
  }
}

/// Pinned under the list while at least one student is ticked: the two bulk
/// actions, with a progress line while a run is in flight.
class _BulkActionBar extends StatelessWidget {
  const _BulkActionBar({
    required this.busy,
    required this.done,
    required this.total,
    required this.onGrant,
    required this.onRevoke,
  });

  final bool busy;

  /// Where a run has got to — `'3 / 10'`, so the label can say so.
  final int done;
  final int total;
  final VoidCallback onGrant;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      elevation: 8,
      shadowColor: theme.colorScheme.shadow,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (busy) ...<Widget>[
              LinearProgressIndicator(
                value: total == 0 ? null : (done / total).clamp(0.0, 1.0),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text(
                  '$done / $total…',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: <Widget>[
                  // Both Expanded: at 360 px / 1.3× text the two labels
                  // share the strip evenly instead of one squeezing the
                  // other into an overflow.
                  Expanded(
                    child: FilledButton(
                      onPressed: busy ? null : onGrant,
                      child: const Text('Grant 30 days'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.coral,
                        side: BorderSide(
                          color: AppColors.coral.withValues(alpha: 0.6),
                        ),
                      ),
                      onPressed: busy ? null : onRevoke,
                      child: const Text('Revoke premium'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Grant 30 days of premium to N students?" — with every student named, so
/// the admin can eyeball the list before anything is written.
class _BulkConfirmDialog extends StatelessWidget {
  const _BulkConfirmDialog({
    required this.active,
    required this.users,
    required this.onCopied,
  });

  final bool active;
  final List<AdminUserRow> users;
  final VoidCallback onCopied;

  @override
  Widget build(BuildContext context) {
    final String noun = users.length == 1 ? 'student' : 'students';
    final TextTheme text = Theme.of(context).textTheme;
    final String caption = active
        ? 'Each plan runs 30 days from today — or from the plan end already '
            'on file where that is later, so a running subscription is never '
            'shortened.'
        : 'Premium locks for these students at once. Accounts, pages and '
            'saved lessons stay.';
    return AlertDialog(
      title: Text(
        active
            ? 'Grant 30 days of premium to ${users.length} $noun?'
            : 'Revoke premium from ${users.length} $noun?',
      ),
      // A SingleChildScrollView, not a ListView: AlertDialog measures its
      // content with IntrinsicWidth, and a shrink-wrapping viewport refuses to
      // report intrinsic dimensions (asserts in debug). The dialog bounds the
      // height, so a long selection still scrolls.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                caption,
                style: text.bodySmall?.copyWith(color: AppColors.inkSoft),
              ),
            ),
            for (final AdminUserRow user in users)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  user.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                trailing:
                    AdminStudentIdChip(fullId: user.id, onCopied: onCopied),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: active
              ? null
              : FilledButton.styleFrom(
                  backgroundColor: AppColors.coral,
                  foregroundColor: Colors.white,
                ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(active ? 'Grant' : 'Revoke'),
        ),
      ],
    );
  }
}
