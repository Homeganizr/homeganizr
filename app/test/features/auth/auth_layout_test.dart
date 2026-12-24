import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/auth/auth_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/support.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester tester, String id, String title) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: arcadeTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: AuthLayout(
          id: id,
          title: title,
          children: [ArcadeButton(id: 'send', label: 'Send', onPressed: () {})],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the heading takes the focus when the screen arrives, and when another takes its place', (tester) async {
    final heading = byId('heading.page');
    await show(tester, 'form', 'Forgot your password?');
    expect(tester.getSemantics(heading), isSemantics(label: 'Forgot your password?', isFocused: true));

    Focus.of(tester.element(find.text('Send'))).requestFocus();
    await tester.pump();
    await show(tester, 'form', 'Mot de passe oublié ?');
    expect(tester.getSemantics(heading), isSemantics(isFocused: false));

    await show(tester, 'sent', 'Check your inbox');
    expect(tester.getSemantics(heading), isSemantics(label: 'Check your inbox', isFocused: true));
  });

  testWidgets('the skip link is the first stop of the Tab key and leads to the heading', (tester) async {
    await show(tester, 'form', 'Forgot your password?');
    Focus.of(tester.element(find.text('Send'))).requestFocus();
    await tester.pump();
    await tab(tester);
    final skip = byId('link.skip');
    expect(tester.getSemantics(skip), isSemantics(isFocused: true));
    expect(tester.getTopLeft(skip), const Offset(12, 12));
    await tester.tap(skip);
    await tester.pump();
    expect(tester.getSemantics(byId('heading.page')), isSemantics(isFocused: true));
  });
}
