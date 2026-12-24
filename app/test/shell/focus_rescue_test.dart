import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/route_change.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import '../design/support.dart';

void main() {
  setUpAll(loadFonts);

  Future<ValueNotifier<int>> open(WidgetTester tester) async {
    final step = ValueNotifier(0);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: PageScroll(
              child: ValueListenableBuilder(
                valueListenable: step,
                builder: (context, step, _) => Column(
                  children: [
                    const ScreenHeading(
                      title: 'Now',
                      child: Heading('Now', look: HeadingLook.h1, id: 'page'),
                    ),
                    ArcadeButton(id: 'other', label: 'Other', onPressed: () {}),
                    if (step < 2) ArcadeButton(id: 'mine', label: 'Mine', onPressed: step == 0 ? () {} : null),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(step.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: arcadeTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => RouteChange(router: router, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    return step;
  }

  bool headingHasFocus() => FocusManager.instance.primaryFocus?.debugLabel == 'heading of the screen';

  for (final (name, to) in [('goes away', 2), ('is disabled', 1)]) {
    testWidgets('the control with the focus $name: the heading of the screen takes it', (tester) async {
      final step = await open(tester);
      await tab(tester);
      await tab(tester);
      expect(headingHasFocus(), isFalse);
      step.value = to;
      await tester.pumpAndSettle();
      expect(headingHasFocus(), isTrue);
    });
  }

  testWidgets('a control that goes away without the focus moves nothing', (tester) async {
    final step = await open(tester);
    await tab(tester);
    final before = FocusManager.instance.primaryFocus;
    step.value = 2;
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, before);
  });
}
