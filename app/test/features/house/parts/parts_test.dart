import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/query/query.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/house/parts/announcer.dart';
import 'package:homeganizr/features/house/parts/day_label.dart';
import 'package:homeganizr/features/house/parts/keep_focus.dart';
import 'package:homeganizr/features/house/parts/list_read.dart';

import '../../../core/support.dart';
import '../../../design/support.dart';
import '../frame_entries.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('the same words twice are heard twice: the region is empty in between', (tester) async {
    final announcer = Announcer();
    addTearDown(announcer.dispose);
    final heard = <String>[];
    announcer.addListener(() => heard.add(announcer.said));
    await pumpDesign(tester, AnnouncerRegion(announcer, id: 'test'));
    for (var i = 0; i < 2; i++) {
      announcer.say('Removed.');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(tester.getSemantics(byId('said.test')).label, 'Removed.');
    }
    expect(heard, ['Removed.', '', 'Removed.']);
  });

  testWidgets('words that still wait are not said after the panel has gone', (tester) async {
    final announcer = Announcer()..say('Removed.');
    announcer.dispose();
    announcer.say('Late.');
    await tester.pump(const Duration(seconds: 1));
    expect(announcer.said, '');
  });

  testWidgets('an answer moves the focus from its own form or from nowhere, never from another field', (tester) async {
    final form = FocusPlace.placeNode('form');
    final inside = FocusNode();
    final target = FocusNode();
    final elsewhere = FocusNode();
    for (final node in [form, inside, target, elsewhere]) {
      addTearDown(node.dispose);
    }
    Widget key(String id, FocusNode node) =>
        ArcadeButton(key: ValueKey(id), id: id, label: id, focusNode: node, onPressed: () {});
    // The page takes the focus of a key that goes away.
    Widget page({required bool withInside}) => PageScroll(
      child: Column(
        children: [
          FocusPlace(
            node: form,
            child: Column(children: [if (withInside) key('inside', inside), key('target', target)]),
          ),
          key('elsewhere', elsewhere),
        ],
      ),
    );
    await pumpDesign(tester, page(withInside: true));

    elsewhere.requestFocus();
    await tester.pump();
    moveKeyboard(target, scope: form);
    await tester.pump();
    await tester.pump();
    expect(elsewhere.hasFocus, isTrue);

    inside.requestFocus();
    await tester.pump();
    expect(keyboardStillIn(form), isTrue);
    await pumpDesign(tester, page(withInside: false));
    moveKeyboard(target, scope: form);
    await tester.pump();
    await tester.pump();
    expect(target.hasFocus, isTrue);
  });

  testWidgets('a list that failed keeps its key and focus while it is read again, then gives the focus to its place', (
    tester,
  ) async {
    final place = FocusPlace.placeNode('list');
    addTearDown(place.dispose);
    Future<void> show(Answer<String> answer) => pumpDesign(
      tester,
      FocusPlace(
        node: place,
        child: ListRead<String>(
          id: 'things',
          answer: answer,
          loading: 'Reading…',
          failed: 'Not read.',
          retry: 'Try again',
          onRetry: () {},
          place: place,
          builder: (context, data) => ArcadeText(data, style: context.type.body),
        ),
      ),
    );
    await show(const Answer(reading: true));
    expect(byId('loading.things'), findsOneWidget);
    await show(const Answer(failure: 'lost'));
    expect(find.text('Not read.'), findsOneWidget);
    await tab(tester);
    bool keyHasFocus() => Focus.of(tester.element(find.text('Try again'))).hasFocus;
    expect(keyHasFocus(), isTrue);
    await show(const Answer(failure: 'lost', reading: true));
    expect(keyHasFocus(), isTrue);
    await show(const Answer(data: 'The list'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Try again'), findsNothing);
    expect(place.hasPrimaryFocus, isTrue);
  });

  coreTest('a moment is a day of the household, with the year only when it is another one', (core) async {
    await core.open(me: me());
    core.server.handlers.clear();
    final now = core.time.now().toUtc();
    core.show(dayLabelProvider);
    await core.wait();
    final label = core.container.read(dayLabelProvider);
    final lateEvening = DateTime.utc(now.year, 6, 1, 23);
    expect(label.dayOf(lateEvening), '${now.year}-06-02');
    expect(label.dayMonth(lateEvening), '2 June');
    expect(label.dayMonth(DateTime.utc(now.year + 2, 6, 1, 23)), '2 June ${now.year + 2}');
    expect(DayLabel.together('2 June'), '2\u00a0June');
  }, overrides: [zoneOffsetOverride(const Duration(hours: 2))]);
}
