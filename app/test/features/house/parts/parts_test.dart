import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/query/query.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/house/parts/day_label.dart';
import 'package:homeganizr/features/house/parts/list_read.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../../core/support.dart';
import '../../../design/support.dart';
import '../frame_entries.dart';

void main() {
  setUpAll(loadFonts);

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
