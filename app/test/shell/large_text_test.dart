import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/menu.dart';

import '../features/support.dart';
import '../features/tasks/editor/editor.dart' show Editor;
import '../features/tasks/entries.dart' as sent;
import '../features/things/places/entries.dart' show house, listPlaces;

/// The largest text of iOS for the rest of the system, and the largest of its accessibility sizes.
const _sizes = [1.35, 3.12];

void main() {
  setUpAll(loadFonts);

  void scaleTo(Core core, double scale) {
    core.tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  for (final scale in _sizes) {
    // As tall as the page, so that nothing scrolls below the menu.
    for (final (name, width) in [('phone', 375.0), ('phone on its side', 844.0), ('tablet on its side', 1210.0)]) {
      for (final path in ['/now', '/things', '/things/garage', '/things/items/new', '/house', '/signin', '/server']) {
        screenTest('$path fits a $name with text $scale times as large', size: Size(width, 12000), (core) async {
          scaleTo(core, scale);
          core.server.handlers[listPlaces] = (_) => json(200, house);
          core.server.handlers['GET /api/v1/now'] = (_) => json(200, sent.now());
          final signedOut = path == '/signin' || path == '/server';
          await openApp(core, path, me: signedOut ? null : member(language: 'fr'));
          // A box that is too small fails the test by itself.
          expectWordsApart(core.tester, within: find.byType(PageScroll));
          final bar = find.byType(MenuBar);
          if (bar.evaluate().isNotEmpty) expectWordsApart(core.tester, within: bar);
        });
      }
      screenTest('a new task fits a $name with text $scale times as large', size: Size(width, 12000), (core) async {
        scaleTo(core, scale);
        await core.openEditor(language: 'fr');
        expectWordsApart(core.tester, within: find.byType(PageScroll));
      });
    }
  }

  screenTest('on a phone with the largest text, the keys of a form stand at its end', size: phone, (core) async {
    scaleTo(core, _sizes.last);
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things/items/new', me: member());
    core.tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await core.wait();
    expect(find.descendant(of: find.byType(PageScroll), matching: byId('button.item.save')), findsOneWidget);
    core.tester.view.viewInsets = FakeViewPadding.zero;
    scaleTo(core, 1);
    await core.wait();
    expect(find.descendant(of: find.byType(PageScroll), matching: byId('button.item.save')), findsNothing);
  });
}
