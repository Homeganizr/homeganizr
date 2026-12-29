import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/shell.dart';

import '../features/support.dart';

const _signOut = 'DELETE /api/v1/session';

/// The page of an address that no route has: the frame, with little in it.
const _plainPage = '/nowhere';

void main() {
  setUpAll(loadFonts);

  /// What has the focus: the nearest name around it.
  String? focused(WidgetTester tester) {
    String? name;
    void look(Element element) {
      if (name != null) return;
      final widget = element.widget;
      if (widget is Semantics) name = widget.properties.identifier;
      element.visitChildren(look);
    }

    final context = FocusManager.instance.primaryFocus?.context;
    context?.visitAncestorElements((element) {
      if (element.widget is Semantics) name = (element.widget as Semantics).properties.identifier;
      return name == null && element.widget is! Pressable && element.widget is! ShellPage;
    });
    if (name == null) context?.visitChildElements(look);
    return name;
  }

  Future<List<String?>> stops(WidgetTester tester, int count) async {
    final names = <String?>[];
    for (var i = 0; i < count; i++) {
      await tab(tester);
      names.add(focused(tester));
    }
    return names;
  }

  bool isCurrent(WidgetTester tester, String key) =>
      tester.widget<NavKey>(find.ancestor(of: byId('link.nav.$key'), matching: find.byType(NavKey)).first).current;

  group('the menu', () {
    screenTest('a phone has a bar at the bottom with four places and Add, and House at the top', size: phone, (
      core,
    ) async {
      await openApp(core, '/upcoming', me: member());
      final keys = ['now', 'upcoming', 'tasks', 'things'];
      final tops = {for (final key in keys) core.tester.getRect(byId('link.nav.$key')).top};
      expect(tops, hasLength(1));
      expect(tops.single, greaterThan(700));
      expect(core.tester.getRect(byId('link.nav.house')).top, lessThan(60));
      expect([for (final key in keys) isCurrent(core.tester, key)], [false, true, false, false]);
      expect(byId('button.sign-out'), findsNothing);
      // Four keys of one width, from one side of the bar to the other.
      final rects = [for (final key in keys) core.tester.getRect(byId('link.nav.$key'))];
      for (final rect in rects) {
        expect(rect.width, closeTo(rects.first.width, 0.5));
      }
      expect(rects.first.left, closeTo(8, 0.5));
      expect(rects.last.right, closeTo(phone.width - 12, 0.5));
      expect(byId('link.nav.add'), findsNothing);
    });

    for (final path in ['/now', '/upcoming', '/tasks']) {
      screenTest('a phone has "Add task" in the head of $path, under the title', size: phone, (core) async {
        final router = await openApp(core, path, me: member());
        final key = core.tester.getRect(byId('link.add-task'));
        expect(key.top, greaterThan(core.tester.getRect(byId('heading.page')).bottom));
        expect(core.tester.getSemantics(byId('link.add-task')).getSemanticsData().label, 'Add task');
        await core.tester.tap(byId('link.add-task'));
        await core.wait();
        expect(addressOf(router), '/tasks/new');
      });
    }

    for (final path in ['/things', '/house']) {
      screenTest('a phone has no "Add task" on $path', size: phone, (core) async {
        await openApp(core, path, me: member());
        expect(byId('link.add-task'), findsNothing);
      });
    }

    screenTest('a computer has them in a rail, with the member and "Sign out", and Add in the head of the page', (
      core,
    ) async {
      await openApp(core, '/house', me: member());
      final keys = ['now', 'upcoming', 'tasks', 'things', 'house'];
      final places = [for (final key in keys) core.tester.getRect(byId('link.nav.$key'))];
      expect({for (final place in places) place.left}, {20.0});
      expect(places.first.top, 82);
      expect(isCurrent(core.tester, 'house'), isTrue);
      expect(byId('link.nav.add'), findsNothing);
      expect(byId('link.add-task'), findsOneWidget);
      expect(byId('button.sign-out'), findsOneWidget);
    });

    for (final (width, computer) in [(999.0, false), (1000.0, true)]) {
      screenTest('the rail starts at 1000px: $width', size: Size(width, 800), (core) async {
        await openApp(core, '/tasks', me: member());
        expect(byId('button.sign-out'), computer ? findsOneWidget : findsNothing);
      });
    }

    screenTest('a task on a phone has no bar at the bottom', size: phone, (core) async {
      await openApp(core, '/things/items/i1', me: member());
      expect(byId('link.nav.now'), findsNothing);
      expect(byId('link.nav.house'), findsOneWidget);
    });

    screenTest('a task is not "All tasks", a place is in "Things"', (core) async {
      final router = await openApp(core, '/tasks/t1', me: member());
      expect(isCurrent(core.tester, 'tasks'), isFalse);
      router.go('/things/p1');
      await core.wait();
      expect(isCurrent(core.tester, 'things'), isTrue);
    });

    screenTest('the filter follows between the lists of tasks, and nowhere else', size: phone, (core) async {
      const room = '0198b000-0000-7000-8000-000000000001';
      final router = await openApp(core, '/tasks?who=me&room=$room&q=lamp', me: member());
      Future<void> press(String key) async {
        await core.tester.tap(byId(key));
        await core.wait();
      }

      await press('link.nav.upcoming');
      expect(router.state.uri.queryParameters, {'who': 'me', 'room': room});
      expect(router.state.uri.path, '/upcoming');
      await press('link.logo');
      expect(addressOf(router), '/now?who=me&room=$room');
      await press('link.nav.things');
      expect(addressOf(router), '/things');
      await press('link.nav.now');
      expect(addressOf(router), '/now');
      await press('link.add-task');
      expect(addressOf(router), '/tasks/new');
    });

    for (final language in ['en', 'fr', 'es']) {
      for (final (size, scale) in [
        (const Size(320, 640), 1.0),
        (phone, 1.0),
        (phone, 2.0),
        (const Size(768, 1024), 1.3),
        (computer, 1.0),
        (const Size(1000, 420), 1.3),
      ]) {
        screenTest('its words stay apart in $language at ${size.width.toInt()}px, text x$scale', size: size, (
          core,
        ) async {
          core.tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
          await openApp(core, _plainPage, me: member(language: language));
          expect(core.tester.takeException(), isNull);
          expectWordsApart(core.tester);
        });
      }
    }

    screenTest('the bar stays above the home line of a phone, and the page below its clock', size: phone, (core) async {
      core.tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      core.tester.view.viewPadding = const FakeViewPadding(top: 59, bottom: 34);
      await openApp(core, '/things', me: member());
      expect(core.tester.getRect(byId('link.nav.now')).bottom, 812 - 34 - 14);
      expect(core.tester.getRect(byId('link.logo')).top, greaterThan(59));
    });
  });

  screenTest('the wheel over the rail moves the page', size: const Size(1000, 420), (core) async {
    core.tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
    core.tester.view.physicalSize = const Size(1000, 300);
    await openApp(core, '/house', me: member());
    final page = core.tester.state<ScrollableState>(
      find.descendant(of: find.byType(PageScroll), matching: find.byType(Scrollable)).first,
    );
    expect(page.position.maxScrollExtent, greaterThan(0));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(240, 5));
    // The rail is taller than this window: it scrolls to its own end first.
    for (var i = 0; i < 2; i++) {
      await core.tester.sendEventToBinding(mouse.scroll(const Offset(0, 5000)));
      await core.tester.pump();
    }
    expect(page.position.pixels, greaterThan(0));
  });

  group('the keyboard', () {
    screenTest('its order on a computer: skip link, head, page, menu', (core) async {
      await openApp(core, _plainPage, me: member());
      expect(await stops(core.tester, 10), [
        'link.skip',
        'link.logo',
        'link.me',
        'button.sign-out',
        'link.not-found.now',
        for (final key in ['now', 'upcoming', 'tasks', 'things', 'house']) 'link.nav.$key',
      ]);
    });

    screenTest('its order on a phone', size: phone, (core) async {
      await openApp(core, _plainPage, me: member());
      expect(await stops(core.tester, 9), [
        'link.skip',
        'link.logo',
        'link.nav.house',
        'link.me',
        'link.not-found.now',
        for (final key in ['now', 'upcoming', 'tasks', 'things']) 'link.nav.$key',
      ]);
    });

    /// The browser puts the parts of the page in the order of this tree.
    for (final (name, size) in [('computer', computer), ('low window', const Size(1000, 420)), ('phone', phone)]) {
      screenTest('a screen reader meets the page before the menu too: $name', size: size, (core) async {
        await openApp(core, _plainPage, me: member());
        final met = <String>[];
        void visit(SemanticsNode node) {
          final data = node.getSemanticsData();
          if (data.role == SemanticsRole.main) met.add('page');
          if (data.role == SemanticsRole.navigation) met.add('menu');
          if (['link.skip', 'link.logo', 'button.sign-out', 'heading.page'].contains(data.identifier)) {
            met.add(data.identifier);
          }
          if (node.mergeAllDescendantsIntoThisNode) return;
          node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder).forEach(visit);
        }

        visit(core.tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
        expect(met, ['link.skip', 'link.logo', if (size != phone) 'button.sign-out', 'page', 'heading.page', 'menu']);
      });
    }

    screenTest('the skip link has an address, because HTML has no link without one', (core) async {
      await openApp(core, '/things?q=lamp', me: member());
      final skip = core.tester.getSemantics(byId('link.skip')).getSemanticsData();
      expect(skip.flagsCollection.isLink, isTrue);
      expect(skip.linkUrl, Uri.parse('/things?q=lamp#main'));
    });

    screenTest('the skip link shows with the focus and leads past the head of the frame', (core) async {
      await openApp(core, '/things', me: member());
      double foot() => core.tester.getRect(byId('link.skip')).bottom;
      expect(foot(), 1);
      await tab(core.tester);
      expect(foot(), greaterThan(20));
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.tester.pump();
      expect(foot(), 1);
      expect(await stops(core.tester, 1), ['link.add-task']);
    });
  });

  group('a change of screen', () {
    String? title;
    setUp(() {
      title = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setApplicationSwitcherDescription') {
            title = (call.arguments as Map<Object?, Object?>)['label'] as String?;
          }
          return null;
        },
      );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    screenTest('the title follows the heading, in the language on screen', (core) async {
      final router = await openApp(core, '/things', me: member());
      expect(title, 'Things · Homeganizr');
      router.go('/house');
      await core.wait();
      expect(title, 'House · Homeganizr');
      core.container.read(currentLanguageProvider.notifier).choose('fr');
      await core.wait();
      await core.wait();
      expect(title, 'Maison · Homeganizr');
    });

    screenTest('the focus stays when the app opens on an address of a member and the gate leads to sign-in', (
      core,
    ) async {
      bool onHeading() =>
          FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<ScreenHeading>() != null;
      final router = await openApp(core, '/now');
      expect(addressOf(router), '/signin');
      expect(onHeading(), isFalse);
      router.go('/forgot-password');
      await core.wait();
      expect(onHeading(), isTrue);
    });

    screenTest('the focus moves to the new heading, but not on the first screen', (core) async {
      final router = await openApp(core, '/things', me: member());
      expect(focused(core.tester), isNot('heading.page'));
      await core.tester.tap(byId('link.nav.house'));
      await core.wait();
      expect(focused(core.tester), 'heading.page');
      // From there Tab goes on into the page.
      expect(await stops(core.tester, 2), ['link.house.things', 'link.house.me']);
      // Another filter is not another screen.
      router.go('/upcoming');
      await core.wait();
      await tab(core.tester);
      router.go('/upcoming?who=me');
      await core.wait();
      expect(focused(core.tester), 'link.add-task');
    });

    screenTest('also between two places, which are the same route', (core) async {
      core.server.handlers['GET /api/v1/places'] = (_) => json(200, [
        {'id': 'home', 'name': 'Home'},
        for (final id in ['p1', 'p2']) {'id': id, 'name': id, 'parent_id': 'home'},
      ]);
      final router = await openApp(core, '/things/p1', me: member());
      await core.tester.tap(byId('link.nav.things'));
      await core.wait();
      router.go('/things/p1');
      await core.wait();
      await tab(core.tester);
      expect(focused(core.tester), isNot('heading.page'));
      router.go('/things/p2');
      await core.wait();
      expect(focused(core.tester), 'heading.page');
    });
  });

  group('"Sign out"', () {
    screenTest('two presses send one request, and the session ends', (core) async {
      final held = Held();
      core.server.handlers[_signOut] = held.call;
      final router = await openApp(core, '/house', me: member());
      await core.tester.tap(byId('button.sign-out'));
      await core.tester.tap(byId('button.sign-out'));
      await core.wait();
      expect(core.server.count(_signOut), 1);
      held.answer(noContent());
      await core.wait();
      await core.wait();
      expect(router.state.uri.path, '/signin');
    });

    screenTest('a failure is said on the page and goes with the next press', (core) async {
      core.server.handlers[_signOut] = (_) => refusal(500, 'internal');
      await openApp(core, '/house', me: member());
      const words = "We couldn't sign you out, so you're still signed in. Try again in a moment.";
      await core.tester.tap(byId('button.sign-out'));
      await core.wait();
      await core.wait();
      expect(find.text(words), findsOneWidget);
      expect(core.container.read(sessionProvider), isA<SignedIn>());
      final held = Held();
      core.server.handlers[_signOut] = held.call;
      await core.tester.tap(byId('button.sign-out'));
      await core.wait();
      expect(find.text(words), findsNothing);
      held.answer(noContent());
      await core.wait();
    });
  });

  for (final (language, title) in [
    ('en', 'There is no page here'),
    ('fr', "Il n'y a pas de page ici"),
    ('es', 'Aquí no hay ninguna página'),
  ]) {
    screenTest('the not-found screen in $language leads to Now', (core) async {
      final router = await openApp(core, '/nowhere', me: member(language: language));
      expect(find.text(title), findsOneWidget);
      await core.tester.tap(byId('link.not-found.now'));
      await core.wait();
      expect(addressOf(router), '/now');
      // The answer to what Now asked for.
      await core.wait();
      await core.wait();
    });
  }
}
