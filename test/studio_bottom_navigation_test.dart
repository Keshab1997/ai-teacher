import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/studio_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const List<String> _englishLabels = <String>[
  'Home',
  'My study',
  'Profile',
  'Settings',
];

Widget _dockApp({
  required int selectedIndex,
  required ValueChanged<int> onDestinationSelected,
  List<String> labels = _englishLabels,
  bool dark = false,
}) {
  return MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: Scaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: StudioBottomNavigation(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
        labels: labels,
      ),
    ),
  );
}

void main() {
  testWidgets('four studio tabs retain selection and tap behavior',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _dockApp(
          selectedIndex: selected,
          onDestinationSelected: (index) => setState(() => selected = index),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(
      find.byKey(const ValueKey<String>('studio-bottom-navigation')),
      findsOneWidget,
    );

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(selected, 2);
    expect(
      tester
          .widget<NavigationBar>(
            find.byKey(const ValueKey<String>('studio-bottom-navigation')),
          )
          .selectedIndex,
      2,
    );
  });

  testWidgets('narrow Bangla dock supports enlarged text without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _dockApp(
        selectedIndex: 0,
        onDestinationSelected: (_) {},
        labels: const <String>['হোম', 'আমার পড়া', 'প্রোফাইল', 'সেটিংস'],
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
  });

  testWidgets('dark dock renders with the same four destinations',
      (tester) async {
    await tester.pumpWidget(
      _dockApp(
        selectedIndex: 1,
        onDestinationSelected: (_) {},
        dark: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
  });
}
