import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/house/new_token_once.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import '../support.dart';

const _secret = 'not a real token';

void main() {
  setUpAll(loadFonts);

  /// What reached the clipboard.
  late List<String> copied;

  Future<TextEditingController> show(WidgetTester tester, {required bool allowed, VoidCallback? onDone}) async {
    copied = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.setData') return null;
      if (!allowed) throw PlatformException(code: 'copy_fail');
      copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final secret = TextEditingController(text: _secret);
    final heading = FocusNode(skipTraversal: true);
    addTearDown(secret.dispose);
    addTearDown(heading.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [serverOriginProvider.overrideWithValue(homeOrigin)],
        child: MaterialApp(
          theme: arcadeTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: NewTokenOnce(secret: secret, goodUntil: 'Sat 1 Mar', heading: heading, onDone: onDone ?? () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return secret;
  }

  testWidgets('it shows the token, the address of the server and the last day, and nothing can be typed', (
    tester,
  ) async {
    var done = 0;
    await show(tester, allowed: true, onDone: () => done += 1);
    expect(find.text(_secret), findsOneWidget);
    expect(find.text('$homeOrigin/mcp'), findsOneWidget);
    expect(find.text('Good until Sat 1 Mar.'), findsOneWidget);
    expect(find.textContaining('It will not be shown again.'), findsOneWidget);
    for (final field in ['token.secret', 'token.address']) {
      expect(tester.getSemantics(byId('field.$field')), isSemantics(isReadOnly: true));
    }
    await tester.tap(byId('button.token.done'));
    expect(done, 1);
  });

  testWidgets('the name of no part holds the token', (tester) async {
    await show(tester, allowed: true);
    final names = tester.widgetList<Semantics>(find.byType(Semantics)).map((part) => part.properties.identifier);
    expect(names.nonNulls.where((name) => name.contains(_secret)), isEmpty);
  });

  testWidgets('"Copy" puts the token on the clipboard and says "Copied"', (tester) async {
    await show(tester, allowed: true);
    await tester.tap(byId('button.token.copy'));
    await tester.pumpAndSettle();
    expect(copied, [_secret]);
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('when the browser refuses, the token is selected and a note says to copy by hand', (tester) async {
    final secret = await show(tester, allowed: false);
    await tester.tap(byId('button.token.copy'));
    await tester.pumpAndSettle();
    expect(copied, isEmpty);
    expect(find.text('Copying did not work here. Select the token and copy it yourself.'), findsOneWidget);
    expect(secret.selection, const TextSelection(baseOffset: 0, extentOffset: _secret.length));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'the new token');
  });
}
