import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'clay_icon.dart';

/// The floating Warm Study Studio dock used by the primary app tabs.
///
/// Keeping the dock separate from the app shell makes its light/dark and narrow
/// screen behavior independently testable without booting every study service.
class StudioBottomNavigation extends StatelessWidget {
  const StudioBottomNavigation({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.labels,
  }) : assert(labels.length == 4, 'The studio dock has exactly four tabs.');

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<String> labels;

  static const List<String> _iconNames = <String>[
    'home',
    'books',
    'profile',
    'settings',
  ];

  NavigationDestination _destination(String iconName, String label) {
    return NavigationDestination(
      icon: Opacity(
        opacity: 0.68,
        child: ClayIcon(iconName, size: 28),
      ),
      selectedIcon: ClayIcon(iconName, size: 32),
      label: label,
      tooltip: label,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final navigationTheme = NavigationBarTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? const <Color>[
                      AppColors.darkElevated,
                      AppColors.darkSurface,
                    ]
                  : const <Color>[Colors.white, AppColors.paper],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.borderWarm,
              width: 1.15,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.32)
                    : AppColors.indigoDeep.withValues(alpha: 0.12),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.2)
                    : AppColors.ink.withValues(alpha: 0.04),
                blurRadius: 5,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: NavigationBarTheme(
              data: navigationTheme.copyWith(
                height: 76,
                elevation: 0,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                indicatorColor: colorScheme.primary.withValues(
                  alpha: isDark ? 0.28 : 0.12,
                ),
                indicatorShape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                labelTextStyle: WidgetStateProperty.resolveWith((states) {
                  final selected = states.contains(WidgetState.selected);
                  final base = navigationTheme.labelTextStyle?.resolve(states);
                  return (base ?? const TextStyle()).copyWith(
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: 0,
                    fontFamilyFallback: AppTheme.fontFallback,
                  );
                }),
              ),
              child: NavigationBar(
                key: const ValueKey<String>('studio-bottom-navigation'),
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                destinations: <NavigationDestination>[
                  for (var i = 0; i < labels.length; i++)
                    _destination(_iconNames[i], labels[i]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
