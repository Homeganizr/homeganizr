import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  testWidgets('each look shows its words', (tester) async {
    for (final look in NoteLook.values) {
      await pumpDesign(tester, Note('A name is needed.', look: look));
      expect(find.text('A name is needed.'), findsOneWidget);
    }
  });

  testWidgets('a note can have a title and a key', (tester) async {
    var pressed = false;
    await pumpDesign(
      tester,
      Note(
        'It was not sent.',
        title: 'The picture',
        action: ArcadeButton(id: 'again', label: 'Try again', onPressed: () => pressed = true),
      ),
    );
    await tester.tap(byId('button.again'));
    await tester.pumpAndSettle();
    expect(pressed, isTrue);
    expect(find.text('The picture'), findsOneWidget);
  });

  testWidgets('a region is there before its note', (tester) async {
    await pumpDesign(tester, const NoteRegion(id: 'sign-out'));
    expect(byId('note.sign-out'), findsOneWidget);
    await pumpDesign(tester, const NoteRegion(id: 'sign-out', alert: true, child: Note('Try again.')));
    expect(find.text('Try again.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two presses on Refresh reload once', (tester) async {
    var reloads = 0;
    await pumpDesign(
      tester,
      NewVersionNote(text: 'A new version is ready.', refreshLabel: 'Refresh', onRefresh: () => reloads++),
    );
    await tester.tap(byId('button.refresh'));
    await tester.tap(byId('button.refresh'));
    await tester.pumpAndSettle();
    expect(reloads, 1);
  });
}
