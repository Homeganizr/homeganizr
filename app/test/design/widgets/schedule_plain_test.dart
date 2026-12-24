import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  testWidgets('it shows the sentence, the note and the dates', (tester) async {
    await pumpDesign(
      tester,
      const SchedulePlain(
        label: 'In plain words',
        sentence: 'Every 2 weeks.',
        note: 'Fixed to the calendar.',
        datesLabel: 'Next dates',
        dates: [
          NextDate(weekday: 'Wed', date: '2 Dec 2026', semanticDate: 'Wednesday 2 December 2026', today: 'Today'),
        ],
        more: 'Then it ends.',
      ),
    );
    expect(find.text('Every 2 weeks.'), findsOneWidget);
    expect(find.text('Then it ends.'), findsOneWidget);
    expect(find.bySemanticsLabel('Wednesday 2 December 2026, Today'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it waits, and it tells a problem plainly', (tester) async {
    await pumpDesign(tester, const SchedulePlain.waiting(label: 'In plain words', message: 'Working it out…'));
    expect(find.text('Working it out…'), findsOneWidget);
    await pumpDesign(tester, const SchedulePlain.problem(label: 'In plain words', message: 'The end is too early.'));
    expect(find.text('The end is too early.'), findsOneWidget);
    expect(find.text('NEXT DATES'), findsNothing);
  });
}
