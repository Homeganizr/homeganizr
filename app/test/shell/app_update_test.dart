import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/server/app_update.dart';
import 'package:homeganizr/core/server/app_version.dart';
import 'package:homeganizr/core/server/server_health.dart';
import 'package:homeganizr/design/design.dart';

import '../features/support.dart';

const _health = 'GET /api/v1/health';
const _own = '1.0.9';
const _words = 'An update of the app is available.';

final _note = find.descendant(of: byId('note.update'), matching: find.text(_words));

class _Page extends BrowserPage {
  const _Page();
  @override
  bool get canReload => true;
}

/// The server recommends [version], or nothing.
void _recommend(Core core, String? version, {String minimum = '0.0.1'}) => core.server.handlers[_health] = (_) => json(
  200,
  {'status': 'ok', 'version': 'v9.9.9', 'minimum_app_version': minimum, 'recommended_app_version': ?version},
);

void main() {
  setUpAll(loadFonts);

  /// The app on a phone or a tablet, or in a browser.
  void updateTest(
    String name,
    Future<void> Function(Core core) body, {
    Size size = phone,
    String? own = _own,
    bool browser = false,
  }) => screenTest(
    name,
    body,
    size: size,
    overrides: [
      appVersionProvider.overrideWithValue(own),
      if (browser) browserPageProvider.overrideWithValue(const _Page()),
    ],
  );

  /// The app stops and starts again with what the device kept.
  Future<void> restart(Core core) async {
    await core.tester.pumpWidget(const SizedBox());
    core.container
      ..invalidate(serverHealthProvider)
      ..invalidate(appUpdateProvider);
    await openApp(core, '/house', me: member());
  }

  for (final (name, size) in [('phone', phone), ('tablet', computer)]) {
    updateTest('the note is on every screen of a member, on the $name', size: size, (core) async {
      _recommend(core, '1.0.10');
      final router = await openApp(core, '/house', me: member());
      for (final path in ['/house', '/me', '/nowhere']) {
        router.go(path);
        await core.wait();
        expect(_note, findsOneWidget, reason: path);
      }
      expectWordsApart(core.tester);
    });
  }

  updateTest('"Not now" puts it away until the server recommends a higher version', (core) async {
    _recommend(core, '1.0.10');
    await openApp(core, '/house', me: member());
    await core.tester.tap(byId('button.update.dismiss'));
    await core.wait();
    expect(_note, findsNothing);
    expect(core.storage.values[dismissedUpdateKey], '1.0.10');

    await restart(core);
    expect(core.server.count(_health), 2);
    expect(_note, findsNothing);

    _recommend(core, '1.0.11');
    await restart(core);
    expect(_note, findsOneWidget);
  });

  updateTest('a screen reader finds it in its place and is not interrupted by it', (core) async {
    _recommend(core, '1.0.10');
    await openApp(core, '/house', me: member());
    final read = <String>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isLiveRegion, isFalse);
      read.add(data.label);
      for (final child in node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
        visit(child);
      }
    }

    visit(core.tester.getSemantics(byId('note.update')));
    expect(read.where((label) => label.isNotEmpty), [_words, 'Not now']);
  });

  updateTest('"Not now" works with the keyboard, and the focus is not lost', (core) async {
    _recommend(core, '1.0.10');
    await openApp(core, '/house', me: member());
    await tabTo(core.tester, 'button.update.dismiss');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(_note, findsNothing);
    expect(isFocused(core.tester, 'heading.page'), isTrue);
  });

  updateTest('what the device kept and nobody can read hides nothing', (core) async {
    core.storage.values[dismissedUpdateKey] = 'later';
    _recommend(core, '1.0.10');
    await openApp(core, '/house', me: member());
    expect(_note, findsOneWidget);
  });

  for (final (name, version) in [
    ('no version', null),
    ('this very version', _own),
    ('an older version', '1.0.8'),
    ('what is no version', 'v2'),
  ]) {
    updateTest('a server that recommends $name says nothing', (core) async {
      _recommend(core, version);
      await openApp(core, '/house', me: member());
      expect(core.server.count(_health), 1);
      expect(_note, findsNothing);
    });
  }

  for (final size in [phone, computer]) {
    updateTest('a browser never says it, at ${size.width}', size: size, browser: true, (core) async {
      _recommend(core, '1.0.10');
      await openApp(core, '/house', me: member());
      expect(core.server.count(_health), 1);
      expect(_note, findsNothing);
    });
  }

  updateTest('an app without a known version says nothing', own: null, (core) async {
    _recommend(core, '1.0.10');
    await openApp(core, '/house', me: member());
    expect(_note, findsNothing);
  });

  updateTest('it is not there before the sign-in', (core) async {
    _recommend(core, '1.0.10');
    await openApp(core, '/signin');
    expect(byId('button.signin'), findsOneWidget);
    expect(find.text(_words), findsNothing);
  });

  updateTest('an app that is too old shows the full stop, and not the note', (core) async {
    _recommend(core, '1.0.11', minimum: '1.0.10');
    await openApp(core, '/house');
    expect(find.text('This app is too old for the server'), findsOneWidget);
    expect(find.text(_words), findsNothing);
  });

  for (final code in ['en', 'fr', 'es']) {
    updateTest('its words stand apart in $code, 3.12 times as large', size: const Size(320, 12000), (core) async {
      core.tester.platformDispatcher.textScaleFactorTestValue = 3.12;
      addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
      _recommend(core, '1.0.10');
      await openApp(core, '/house', me: member(language: code));
      expect(byId('button.update.dismiss'), findsOneWidget);
      expectWordsApart(core.tester, within: find.byType(PageScroll));
    });
  }
}
