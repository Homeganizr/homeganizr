import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/shell/shell.dart';

import '../features/support.dart';
import '../features/tasks/editor/editor.dart' show Editor;
import '../features/things/places/entries.dart' show house, listPlaces;

void main() {
  setUpAll(loadFonts);

  /// Presses the back key of Android. False: the app does not want it, and the system leaves the app.
  Future<bool> back(Core core) async {
    var left = false;
    core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') left = true;
      return null;
    });
    addTearDown(
      () => core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await core.tester.binding.handlePopRoute();
    await core.wait();
    return !left;
  }

  /// What the app told Android before the gesture starts: whether it wants the way back.
  List<bool> listen(Core core) {
    final told = <bool>[];
    final messenger = core.tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') told.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    return told;
  }

  void phoneTest(String name, Future<void> Function(Core core) body, {TargetPlatform? on}) =>
      screenTest(name, (core) async {
        debugDefaultTargetPlatformOverride = on;
        try {
          core.server.handlers[listPlaces] = (_) => json(200, house);
          await body(core);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }, size: phone);

  for (final path in ['/now', '/upcoming', '/tasks', '/things', '/house']) {
    phoneTest('at $path the system leaves the app', (core) async {
      final router = await openApp(core, path, me: member());
      expect(await back(core), isFalse);
      expect(addressOf(router), path);
    });
  }

  for (final (from, to) in [
    ('/things/home', '/things'),
    ('/things/garage', '/things'),
    ('/things/cupboard', '/things/garage'),
    ('/things/nowhere', '/things'),
    ('/things/cupboard/label', '/things/cupboard'),
    ('/things/lists', '/things'),
    ('/things/items/new?place=cupboard', '/things/cupboard'),
    ('/things/items/drill', '/things'),
    ('/tasks/new', '/now'),
  ]) {
    phoneTest('$from goes back to $to', (core) async {
      final router = await openApp(core, from, me: member());
      expect(await back(core), isTrue);
      expect(addressOf(router), to);
    });
  }

  for (final from in ['/forgot-password', '/create']) {
    phoneTest('$from goes back to sign-in, where the system leaves the app', (core) async {
      core.server.handlers['GET /api/v1/household-creation'] = (_) => json(200, {'open': true});
      final router = await openApp(core, from);
      expect(await back(core), isTrue);
      expect(addressOf(router), '/signin');
      expect(await back(core), isFalse);
    });
  }

  phoneTest('the editor returns to the screen that opened it, with its filter', (core) async {
    final router = await openApp(core, '/upcoming?who=me', me: member());
    openEditor(core.tester.element(find.byType(ShellPage)), '/tasks/new');
    await core.wait();
    expect(await back(core), isTrue);
    expect(addressOf(router), '/upcoming?who=me');
  });

  phoneTest('a dialog closes first', (core) async {
    final router = await openApp(core, '/things/items/new?place=garage', me: member());
    await core.tester.tap(byId('button.item.place'));
    await core.wait();
    expect(byId('dialog.picker'), findsOneWidget);
    expect(await back(core), isTrue);
    expect(byId('dialog.picker'), findsNothing);
    expect(addressOf(router), '/things/items/new?place=garage');
    expect(await back(core), isTrue);
    expect(addressOf(router), '/things/garage');
  });

  phoneTest('an open list closes first', (core) async {
    final router = await core.openEditor(from: '/things');
    await core.tester.ensureVisible(byId('choice.kind.calendar'));
    await core.press('choice.kind.calendar');
    await core.tester.ensureVisible(byId('select.pattern'));
    await core.press('select.pattern');
    expect(byId('select.pattern.list'), findsOneWidget);
    expect(await back(core), isTrue);
    expect(byId('select.pattern.list'), findsNothing);
    expect(addressOf(router), '/tasks/new');
    expect(await back(core), isTrue);
    expect(addressOf(router), '/things');
  });

  phoneTest('Android knows before the gesture whether the app wants it', (core) async {
    final told = listen(core);
    final router = await openApp(core, '/things', me: member());
    core.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    router.go('/things/garage');
    await core.wait();
    expect(told.last, isTrue);
    router.go('/things');
    await core.wait();
    expect(told.last, isFalse);
  });

  group('the swipe from the left edge on iOS', () {
    Future<void> swipe(Core core, Offset from, Offset by) async {
      await core.tester.timedDragFrom(from, by, const Duration(milliseconds: 400));
      await core.wait();
    }

    phoneTest('goes back, and closes a dialog first', on: TargetPlatform.iOS, (core) async {
      final router = await openApp(core, '/things/items/new?place=garage', me: member());
      await core.tester.tap(byId('button.item.place'));
      await core.wait();
      await swipe(core, const Offset(4, 400), const Offset(200, 0));
      expect(byId('dialog.picker'), findsNothing);
      expect(addressOf(router), '/things/items/new?place=garage');
      await swipe(core, const Offset(4, 400), const Offset(200, 0));
      expect(addressOf(router), '/things/garage');
    });

    phoneTest('not from the middle, not when it is short, and not on Now', on: TargetPlatform.iOS, (core) async {
      final router = await openApp(core, '/things/garage', me: member());
      await swipe(core, const Offset(60, 400), const Offset(200, 0));
      await swipe(core, const Offset(4, 400), const Offset(40, 0));
      await swipe(core, const Offset(4, 400), const Offset(20, -200));
      expect(addressOf(router), '/things/garage');
      router.go('/now');
      await core.wait();
      await swipe(core, const Offset(4, 400), const Offset(200, 0));
      expect(addressOf(router), '/now');
    });

    phoneTest('is not there on Android, which has its own', on: TargetPlatform.android, (core) async {
      final router = await openApp(core, '/things/garage', me: member());
      await swipe(core, const Offset(4, 400), const Offset(200, 0));
      expect(addressOf(router), '/things/garage');
    });
  });
}
