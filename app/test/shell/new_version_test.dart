import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/live/new_version.dart';

import '../features/support.dart';

/// A page in a browser that counts its reloads.
class _Page extends BrowserPage {
  const _Page(this._reloads);
  final List<int> _reloads;

  @override
  bool get canReload => true;

  @override
  bool reload() {
    _reloads.add(1);
    return true;
  }
}

void main() {
  setUpAll(loadFonts);

  test('only two different releases make a new version', () {
    for (final (server, own, expected) in [
      ('v1.1.0', 'v1.0.0', true),
      ('1.1.0', 'v1.0.0', true),
      // An older server is another version too.
      ('v1.0.0', 'v1.1.0', true),
      ('v1.0.0', '1.0.0', false),
      ('v1.1.0', 'dev', false),
      ('dev', 'v1.0.0', false),
      ('v1.1.0-3-gabc123', 'v1.0.0', false),
      ('v1.1.0', 'v1.0.0-dirty', false),
    ]) {
      expect(isNewVersion(server, own), expected, reason: '$server beside $own');
    }
  });

  const words = 'A new version is ready.';

  /// The app of the version [own]. Answers the list of its reloads.
  void noteTest(String name, Future<void> Function(Core core, List<int> reloads) body, {String? own, Size? size}) {
    final reloads = <int>[];
    coreTest(
      name,
      (core) async {
        core.tester.view
          ..physicalSize = size ?? computer
          ..devicePixelRatio = 1;
        addTearDown(core.tester.view.reset);
        await openApp(core, '/things', me: member());
        await body(core, reloads);
        await core.tester.pumpWidget(const SizedBox());
        await core.wait();
      },
      overrides: [
        if (own != null) ownVersionProvider.overrideWithValue(own),
        browserPageProvider.overrideWithValue(_Page(reloads)),
      ],
    );
  }

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    noteTest('the note comes with the greeting and stays, on the $name', own: 'v1.0.0', size: size, (core, _) async {
      core.socket.hello('v1.0.0');
      await core.wait();
      expect(find.text(words), findsNothing);
      core.socket.hello('v1.1.0');
      await core.wait();
      expect(find.descendant(of: byId('note.new-version'), matching: find.text(words)), findsOneWidget);
      expectWordsApart(core.tester);
      // Another copy of the server, or one that went back, does not take it away.
      core.socket.hello('v1.0.0');
      await core.wait();
      expect(find.text(words), findsOneWidget);
    });
  }

  noteTest('"Refresh" pressed twice loads the page once', own: 'v1.0.0', (core, reloads) async {
    core.socket.hello('v1.1.0');
    await core.wait();
    expect(reloads, isEmpty);
    await core.tester.tap(byId('button.refresh'));
    await core.tester.tap(byId('button.refresh'));
    await core.wait();
    expect(reloads, hasLength(1));
  });

  noteTest('a build without a version never says it', (core, _) async {
    core.socket.hello('v1.1.0');
    await core.wait();
    expect(find.text(words), findsNothing);
  });
}
