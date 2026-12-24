import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/format/format.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/shell.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../design/support.dart' show pumpDesign;
import '../features/support.dart';

void _nothing() {}

/// A long form in the frame. Its keys are pinned on a phone, and in the page on a computer.
class _Form extends StatelessWidget {
  const _Form();

  @override
  Widget build(BuildContext context) {
    const keys = FormKeys(
      main: ArcadeButton(id: 'save', label: 'Save', size: ButtonSize.lg, onPressed: _nothing),
      others: [ArcadeButton(id: 'cancel', label: 'Cancel', size: ButtonSize.lg, onPressed: _nothing)],
    );
    return ShellPage(
      menuOnPhone: false,
      formKeys: keys,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 30,
        children: [
          for (var i = 0; i < 20; i++) ArcadeButton(id: 'k$i', label: 'Key $i', onPressed: _nothing),
          if (context.isComputer) keys,
        ],
      ),
    );
  }
}

void main() {
  setUpAll(loadFonts);

  Future<void> open(Core core) async {
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const _Form())],
    );
    addTearDown(router.dispose);
    await core.tester.pumpWidget(
      UncontrolledProviderScope(
        container: core.container,
        child: MaterialApp.router(
          theme: arcadeTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await core.wait();
  }

  double top(WidgetTester tester, String id) => tester.getRect(byId(id)).top;
  double bottom(WidgetTester tester, String id) => tester.getRect(byId(id)).bottom;
  double scrolled(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

  screenTest('on a phone the keys stay at the foot, above the safe area and the keyboard', size: phone, (core) async {
    final tester = core.tester;
    tester.view
      ..padding = const FakeViewPadding(bottom: 34)
      ..viewPadding = const FakeViewPadding(bottom: 34);
    await open(core);
    expect(byId('link.nav.now'), findsNothing);
    expect(bottom(tester, 'button.save'), 812 - 34 - 16);
    expect(tester.getSize(byId('button.save')).width, greaterThan(tester.getSize(byId('button.cancel')).width));
    tester.view
      ..padding = FakeViewPadding.zero
      ..viewInsets = const FakeViewPadding(bottom: 300);
    await core.wait();
    expect(bottom(tester, 'button.save'), 812 - 300 - 16);
  });

  testWidgets('with equal, the keys share the line on a phone, and stay under each other on a computer', (
    tester,
  ) async {
    Widget key(String id, String label) => ArcadeButton(id: id, label: label, size: ButtonSize.lg, onPressed: _nothing);
    final keys = FormKeys(equal: true, main: key('save', 'Save changes'), others: [key('cancel', 'Cancel')]);
    Rect at(String id) => tester.getRect(byId('button.$id'));
    await pumpDesign(tester, SizedBox(width: 335, child: keys), size: phone);
    expect((at('save').width, at('cancel').width), (161, 161));
    expect(at('save').top, at('cancel').top);
    await pumpDesign(tester, SizedBox(width: 240, child: keys), size: const Size(280, 600));
    expect((at('save').width, at('cancel').width), (240, 240));
    expect(at('cancel').top, greaterThan(at('save').bottom));
    await pumpDesign(tester, SizedBox(width: 300, child: keys), size: computer);
    expect(at('cancel').top, greaterThan(at('save').bottom));
  });

  screenTest('on a computer they are in the page, once', (core) async {
    await open(core);
    expect(byId('button.save'), findsOneWidget);
    expect(top(core.tester, 'button.save'), greaterThan(800));
  });

  screenTest('a control that the keyboard reaches is clear of the keys, by the smallest move', size: phone, (
    core,
  ) async {
    final tester = core.tester;
    await open(core);
    final foot = top(tester, 'button.save') - 14;
    var before = scrolled(tester);
    for (var i = 0; i < 20; i++) {
      Focus.of(tester.element(find.descendant(of: byId('button.k$i'), matching: find.byType(Face)))).requestFocus();
      await core.wait();
      expect(bottom(tester, 'button.k$i') + 8, lessThanOrEqualTo(foot + 0.5));
      expect(scrolled(tester) - before, inInclusiveRange(0, 80));
      before = scrolled(tester);
    }
    expect(before, greaterThan(300));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await core.wait();
    expect(hasRing(tester, byId('button.save')), isTrue);
    expect(scrolled(tester), before);
  });

  screenTest('a pressed control that is half hidden comes into view after the press', size: phone, (core) async {
    final tester = core.tester;
    await open(core);
    final foot = top(tester, 'button.save') - 14;
    // The foot of the page goes through the middle of a key.
    const id = 'button.k12';
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    page.jumpTo(page.pixels + tester.getRect(byId(id)).center.dy - foot);
    await core.wait();
    final before = scrolled(tester);
    final press = await tester.startGesture(Offset(40, top(tester, id) + 8));
    await core.wait();
    expect(scrolled(tester), before);
    await press.up();
    await core.wait();
    expect(bottom(tester, id) + 8, closeTo(foot, 1));
  });

  testWidgets('the words of a date and a time follow the language and the device', (tester) async {
    late BuildContext context;
    Future<void> pump(Locale language, Locale device) async {
      tester.platformDispatcher.localeTestValue = device;
      await tester.pumpWidget(
        MaterialApp(
          locale: language,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (inner) {
              context = inner;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pump(const Locale('en'), const Locale('en', 'US'));
    expect(dateWords(context, Format('en')).dayFirst, isFalse);
    expect(timeWords(context, Format('en')).show('20:00'), '8:00 PM');
    await pump(const Locale('en'), const Locale('en', 'GB'));
    expect(dateWords(context, Format('en')).dayFirst, isTrue);
    await pump(const Locale('fr'), const Locale('en', 'US'));
    final french = dateWords(context, Format('fr'));
    expect((french.dayFirst, french.placeholder), (true, 'jj/mm/aaaa'));
    expect(french.monthYear('2026-12-05'), 'Décembre 2026');
    expect(timeWords(context, Format('fr')).is12Hour, isFalse);
  });

  screenTest('a screen reader meets the pinned keys after the content of the page', (core) async {
    await open(core);
    final met = <String>[];
    void visit(SemanticsNode node) {
      final id = node.getSemanticsData().identifier;
      if (['link.logo', 'button.k0', 'button.save'].contains(id)) met.add(id);
      node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder).forEach(visit);
    }

    visit(core.tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
    expect(met, ['link.logo', 'button.k0', 'button.save']);
  }, size: phone);
}
