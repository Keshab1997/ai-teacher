import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Deterministic subject color & icon mapping across English and বাংলা labels.
@immutable
class StudySubjectStyle {
  const StudySubjectStyle({
    required this.accent,
    required this.tint,
    required this.icon,
  });

  final Color accent;
  final Color tint;
  final IconData icon;

  static StudySubjectStyle of(String rawSubject, {bool isDark = false}) {
    final s = rawSubject.trim().toLowerCase();
    Color base;
    IconData icon;
    if (s.contains('account') ||
        s.contains('হিসাব') ||
        s.contains('econ') ||
        s.contains('অর্থ')) {
      base = AppColors.indigo;
      icon = Icons.calculate_rounded;
    } else if (s.contains('math') || s.contains('গণিত') || s.contains('অঙ্ক')) {
      base = AppColors.indigo;
      icon = Icons.functions_rounded;
    } else if (s.contains('physic') ||
        s.contains('chem') ||
        s.contains('ভৌত') ||
        s.contains('রসায়ন') ||
        s.contains('রসায়ন')) {
      base = AppColors.plum;
      icon = Icons.science_rounded;
    } else if (s.contains('bio') ||
        s.contains('life') ||
        s.contains('env') ||
        s.contains('জীবন') ||
        s.contains('পরিবেশ')) {
      base = const Color(0xFF199A78);
      icon = Icons.eco_rounded;
    } else if (s.contains('hist') ||
        s.contains('pol') ||
        s.contains('ইতিহাস') ||
        s.contains('রাষ্ট্র')) {
      base = const Color(0xFFD95F4E);
      icon = Icons.account_balance_rounded;
    } else if (s.contains('geo') || s.contains('ভূগোল')) {
      base = AppColors.sky;
      icon = Icons.public_rounded;
    } else if (s.contains('beng') ||
        s.contains('bangla') ||
        s.contains('eng') ||
        s.contains('lit') ||
        s.contains('বাংলা') ||
        s.contains('ইংরেজি')) {
      base = AppColors.marigoldDeep;
      icon = Icons.auto_stories_rounded;
    } else if (s.contains('comp') ||
        s.contains('code') ||
        s.contains('ict') ||
        s.contains('digital') ||
        s.contains('প্রযুক্তি') ||
        s.contains('কম্পিউটার')) {
      base = const Color(0xFF0E879C);
      icon = Icons.terminal_rounded;
    } else {
      base = AppColors.indigo;
      icon = Icons.menu_book_rounded;
    }

    final accent = isDark ? Color.lerp(base, Colors.white, 0.34)! : base;
    final tint = base.withValues(alpha: isDark ? 0.22 : 0.12);
    return StudySubjectStyle(accent: accent, tint: tint, icon: icon);
  }
}

/// Subtle warm studio ambient glow behind page content so screens never feel
/// flat or sterile in either Light or Dark mode.
class StudyPageBackground extends StatelessWidget {
  const StudyPageBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const <Color>[
                  Color(0xFF171B36),
                  AppColors.darkCanvas,
                  Color(0xFF13162B),
                ]
              : const <Color>[
                  Color(0xFFFFF8EC),
                  AppColors.cream,
                  Color(0xFFF6EBD9),
                ],
          stops: const <double>[0.0, 0.55, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Signature deep-indigo editorial hero card with subtle geometric studio arcs,
/// optional marigold pill badge, responsive trailing visual, and optional footer.
class StudyHeroBanner extends StatelessWidget {
  const StudyHeroBanner({
    super.key,
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeIcon,
    this.trailing,
    this.bottom,
    this.gradientColors,
    this.padding = const EdgeInsets.all(20),
  });

  final String title;
  final String? subtitle;
  final String? badge;
  final IconData? badgeIcon;
  final Widget? trailing;
  final Widget? bottom;
  final List<Color>? gradientColors;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = gradientColors ??
        (isDark
            ? const <Color>[Color(0xFF28317E), Color(0xFF1C2157)]
            : const <Color>[
                AppColors.indigo,
                Color(0xFF3D349E),
                AppColors.indigoDeep,
              ]);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.12 : 0.18),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.indigoDeep.withValues(alpha: isDark ? 0.36 : 0.2),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _HeroStudioArcPainter(),
        child: Padding(
          padding: padding,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showSideTrailing =
                  trailing != null && constraints.maxWidth >= 290;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (badge != null && badge!.trim().isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      AppColors.marigold.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: AppColors.marigold
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    if (badgeIcon != null) ...[
                                      Icon(
                                        badgeIcon,
                                        size: 13,
                                        color: AppColors.marigold,
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    Flexible(
                                      child: Text(
                                        badge!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.marigold,
                                          letterSpacing: 0,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                height: 1.24,
                                letterSpacing: 0,
                              ),
                            ),
                            if (subtitle != null &&
                                subtitle!.trim().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                subtitle!,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.45,
                                  color: Colors.white.withValues(alpha: 0.86),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (showSideTrailing) ...[
                        const SizedBox(width: 12),
                        trailing!,
                      ],
                    ],
                  ),
                  if (bottom != null) ...[
                    const SizedBox(height: 14),
                    bottom!,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HeroStudioArcPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final softGlow = Paint()
      ..color = AppColors.marigold.withValues(alpha: 0.09)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(size.width * 0.92, size.height * 0.12),
      size.shortestSide * 0.55,
      softGlow,
    );

    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.18),
      size.shortestSide * 0.38,
      ringPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.08, size.height * 1.05),
      size.shortestSide * 0.42,
      ringPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Tactile notebook surface card with crisp warm border, soft elevation shadow,
/// optional accent stripe, and ink ripple.
class StudySurfaceCard extends StatelessWidget {
  const StudySurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.accentColor,
    this.backgroundColor,
    this.borderRadius = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? accentColor;
  final Color? backgroundColor;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final bg = backgroundColor ?? scheme.surface;
    final border = accentColor != null
        ? accentColor!.withValues(alpha: isDark ? 0.45 : 0.34)
        : (isDark ? AppColors.darkBorder : AppColors.borderWarm);

    Widget body = Padding(padding: padding, child: child);
    if (accentColor != null) {
      body = Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: Container(
              width: 4.5,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(borderRadius),
                ),
              ),
            ),
          ),
          body,
        ],
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: border, width: 1.15),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.24)
                : AppColors.ink.withValues(alpha: 0.045),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(borderRadius),
                child: body,
              )
            : body,
      ),
    );
  }
}

/// Editorial section title with rounded tinted icon badge and optional trailing
/// widget, keeping vertical rhythm crisp across dashboards and settings.
class StudySectionHeader extends StatelessWidget {
  const StudySectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.accentColor,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? accentColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = accentColor ?? scheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                  color: scheme.onSurface,
                ),
              ),
              if (subtitle != null && subtitle!.trim().isNotEmpty)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
      ],
    );
  }
}

/// Squircle icon container for action rows, settings tiles, and list items.
class StudyIconBadge extends StatelessWidget {
  const StudyIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 42,
    this.iconSize = 20,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final resolved = color ?? scheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: resolved.withValues(alpha: isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.33),
        border: Border.all(
          color: resolved.withValues(alpha: isDark ? 0.34 : 0.22),
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: resolved),
    );
  }
}

/// Subject-colored pill badge with automatic subject icon.
class SubjectAccentBadge extends StatelessWidget {
  const SubjectAccentBadge({
    super.key,
    required this.subject,
    this.compact = false,
  });

  final String subject;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = StudySubjectStyle.of(subject, isDark: isDark);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: style.tint,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: style.accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(style.icon, size: compact ? 12.5 : 14, color: style.accent),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              subject,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11.5 : 12.5,
                fontWeight: FontWeight.w800,
                color: style.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact stat pill for dashboards, revision summaries, and profile metrics.
class StudyStatPill extends StatelessWidget {
  const StudyStatPill({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final accent = color ?? scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkElevated : AppColors.paper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.34 : 0.22),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          StudyIconBadge(
            icon: icon,
            color: accent,
            size: 34,
            iconSize: 17,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
