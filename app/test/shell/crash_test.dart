import 'dart:ui' show Tristate;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/crash.dart';

import '../features/support.dart';

class _Page implements BrowserPage {
  @override
  bool get canReload => true;
  final loads = <String>[];

  @override
  bool reload() {
    loads.add('reload');
    return true;
  }

  @override
  bool open(String path) {
    loads.add(path);
    return true;
  }

  @override
  bool get canOpenTab => true;

  @override
  bool openTab(String url) => true;
}

class _Broken extends StatelessWidget {
  const _Broken();

  @override
  Widget build(BuildContext context) => throw StateError('typed words');
}

void main() {
  setUpAll(loadFonts);
  final page = _Page();
  setUp(page.loads.clear);

  void crashTest(String name, Future<void> Function(Core core) body) => coreTest(name, (core) async {
    core.container.read(currentLanguageProvider.notifier).choose('fr');
    await core.tester.pumpWidget(
      UncontrolledProviderScope(
        container: core.container,
        child: const CrashBoundary(child: _Broken()),
      ),
    );
    expect(core.tester.takeException(), isA<StateError>());
    await core.wait();
    await body(core);
    await core.tester.pumpWidget(const SizedBox());
  }, overrides: [browserPageProvider.overrideWithValue(page)]);

  crashTest('a screen that fails to draw shows the apology in the current language, with the focus and a title', (
    core,
  ) async {
    expect(find.textContaining('Désolé'), findsOneWidget);
    expect(find.byType(PageGrid), findsOneWidget);
    expect(
      core.tester.getSemantics(byId('heading.page')).getSemanticsData().flagsCollection.isFocused,
      Tristate.isTrue,
    );
    expect(core.tester.widgetList<Title>(find.byType(Title)).last.title, contains('Désolé'));
  });

  crashTest('"Reload" loads the page again, once for two presses', (core) async {
    await core.tester.tap(byId('button.crash.reload'));
    await core.tester.tap(byId('button.crash.reload'));
    expect(page.loads, ['reload']);
  });

  crashTest('"Back to Now" opens Now as a fresh page', (core) async {
    await core.tester.tap(byId('link.crash.now'));
    expect(page.loads, ['/now']);
  });
}
