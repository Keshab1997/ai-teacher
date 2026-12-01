import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_console_service.dart';
import '../../theme/app_theme.dart';

/// Shown by the server-backed admin tabs when the build has no Supabase project
/// or no admin session attached.
class AdminNeedsSession extends StatelessWidget {
  const AdminNeedsSession({super.key, this.what = 'this data'});

  final String what;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.marigold.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(Icons.cloud_off_rounded,
                  color: AppColors.indigo, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Server session needed. $what lives in Supabase, so the '
                  'console needs SUPABASE_URL + SUPABASE_ANON_KEY dart-defines '
                  'and an admin access token (Admin gate → “Unlock with server '
                  'session”).',
                  style: const TextStyle(fontSize: 12, height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Thin strip above the tabs while the console shows sample data, so nobody
/// mistakes a preview number for a real one.
class AdminDemoBanner extends StatelessWidget {
  const AdminDemoBanner({super.key, this.onExit});

  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.plum.withValues(alpha: 0.12),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: <Widget>[
              const Icon(Icons.preview_outlined,
                  size: 16, color: AppColors.plum),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Sample-data preview — every student and number here is '
                  'made up. Nothing reaches a server.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
                ),
              ),
              if (onExit != null)
                TextButton(
                  onPressed: onExit,
                  child: const Text('Exit', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading / error / data wrapper for one RPC call.
class AdminServerView<T> extends StatelessWidget {
  const AdminServerView({
    super.key,
    required this.future,
    required this.builder,
    required this.onRetry,
  });

  final Future<T> future;
  final Widget Function(BuildContext context, T data) builder;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (BuildContext context, AsyncSnapshot<T> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final Object? error = snapshot.error;
        if (error != null) {
          final bool notAdmin =
              error is AdminConsoleException && error.notAdmin;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.coral.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      notAdmin ? 'Not an admin session' : 'Could not load',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$error',
                      style: const TextStyle(fontSize: 11.5, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                      onPressed: () => onRetry(),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }
        return builder(context, snapshot.data as T);
      },
    );
  }
}

/// Small rounded label.
class AdminChip extends StatelessWidget {
  const AdminChip({
    super.key,
    required this.label,
    this.color = AppColors.indigo,
    this.filled = false,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: filled ? Colors.white : color,
        ),
      ),
    );
  }
}

/// The student id, the way the console shows it everywhere: a monospace
/// `ID 3F9C1E2A` chip next to the name. Long-press copies the **full** UUID,
/// which is what support pastes into SQL or the Supabase dashboard.
class AdminStudentIdChip extends StatelessWidget {
  const AdminStudentIdChip({
    super.key,
    required this.fullId,
    this.color = AppColors.inkSoft,
    this.onCopied,
  });

  final String fullId;
  final Color color;

  /// Called after the full id landed on the clipboard (for a snackbar).
  final VoidCallback? onCopied;

  @override
  Widget build(BuildContext context) {
    final String short = studentShortId(fullId);
    return Semantics(
      label: 'Student id $short',
      child: GestureDetector(
        onLongPress: fullId.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: fullId));
                onCopied?.call();
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: color.withValues(alpha: 0.18)),
          ),
          child: Text(
            'ID $short',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: color,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}

/// White card with an optional title row.
class AdminSectionCard extends StatelessWidget {
  const AdminSectionCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.margin = const EdgeInsets.only(bottom: 12),
  });

  final Widget child;
  final String? title;
  final Widget? trailing;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title!,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Two-series bar chart (scans vs doubts) with no third-party dependency.
class AdminBarChart extends StatelessWidget {
  const AdminBarChart({
    super.key,
    required this.bars,
    this.height = 130,
    this.labelEvery = 2,
  });

  /// (day label, first series, second series)
  final List<(String, int, int)> bars;
  final double height;
  final int labelEvery;

  @override
  Widget build(BuildContext context) {
    final int maxValue = bars.fold<int>(
      0,
      (int max, (String, int, int) bar) =>
          math.max(max, math.max(bar.$2, bar.$3)),
    );
    final double scale = maxValue == 0 ? 1 : maxValue.toDouble();
    final int n = bars.length;
    // A 90-day chart gives every column ~4 px: the 7-day layout's fixed gap
    // and padding would overflow by a fraction of a pixel (an assertion), and
    // a label per column would wrap to one glyph per line. Dense charts drop
    // the gap and keep at most ~8 labels, each in a slot as wide as the run
    // of columns it stands for.
    final bool dense = n > 40;
    final double pad = dense ? 0.4 : 1.5;
    final int every = math.max(labelEvery, (n + 7) ~/ 8);
    bool labelled(int i) => i % every == 0 || i == n - 1;
    int span(int i) {
      if (i == n - 1) return 1;
      final int next = (i ~/ every + 1) * every;
      return (next < n - 1 ? next : n - 1) - i;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < n; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        // Expanded, not a bare Row: a Column hands its children
                        // an unbounded height, and the bars size themselves as
                        // a fraction of the height they are given.
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Expanded(
                                child: _Bar(
                                  fraction: bars[i].$2 / scale,
                                  color: AppColors.indigo,
                                ),
                              ),
                              if (!dense) const SizedBox(width: 1.5),
                              Expanded(
                                child: _Bar(
                                  fraction: bars[i].$3 / scale,
                                  color: AppColors.mint,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            for (int i = 0; i < n; i++)
              if (labelled(i))
                Expanded(
                  flex: span(i),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      bars[i].$1,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                      style: const TextStyle(
                          fontSize: 8.5, color: AppColors.inkSoft),
                    ),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: fraction <= 0 ? 0.02 : fraction.clamp(0.02, 1.0),
      alignment: Alignment.bottomCenter,
      child: Container(
        decoration: BoxDecoration(
          color: fraction <= 0 ? Colors.black.withValues(alpha: 0.06) : color,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
        ),
      ),
    );
  }
}

/// 1.2k / 14.3k / 2.1M — dashboards read better compacted.
String formatCompact(int value) {
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final double k = value / 1000;
    return '${k < 10 ? k.toStringAsFixed(1) : k.round()}k';
  }
  final double m = value / 1000000;
  return '${m < 10 ? m.toStringAsFixed(1) : m.round()}M';
}

/// `12 Nov 2026` (no intl dependency).
String formatDay(DateTime? date) {
  if (date == null) return '—';
  const List<String> months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

/// `12/11` — compact axis label.
String formatDayShort(DateTime date) => '${date.day}/${date.month}';
