import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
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

  for (final (width, height) in [(375.0, 67.0), (1280.0, 70.0)]) {
    testWidgets('a compact aside takes less room at $width', (tester) async {
      await pumpDesign(
        tester,
        const Note('Ask for an invite.', title: 'Joining?', look: NoteLook.aside, compact: true),
        size: Size(width, 800),
      );
      expect(tester.getSize(find.byType(Note)).height, moreOrLessEquals(height, epsilon: 0.5));
    });
  }

  testWidgets('a region is there before its note', (tester) async {
    await pumpDesign(tester, const NoteRegion(id: 'sign-out'));
    expect(byId('note.sign-out'), findsOneWidget);
    await pumpDesign(tester, const NoteRegion(id: 'sign-out', alert: true, child: Note('Try again.')));
    expect(find.text('Try again.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty region is in the semantics tree, takes no room, and fills without a change of place', (
    tester,
  ) async {
    Future<List<(String, int)>> read({String? first, String? second}) async {
      Widget region(String id, String? words) => NoteRegion(id: id, child: words == null ? null : Note(words));
      await pumpDesign(
        tester,
        Semantics(
          container: true,
          explicitChildNodes: true,
          identifier: 'page',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Heading('Now', look: HeadingLook.h1, id: 'above'),
              region('first', first),
              region('second', second),
              const Heading('Today', look: HeadingLook.h2, id: 'below'),
            ],
          ),
        ),
      );
      return [
        for (final node
            in tester.getSemantics(byId('page')).debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder))
          (node.identifier, node.id),
      ];
    }

    final empty = await read();
    expect([for (final (name, _) in empty) name], ['heading.above', 'note.first', 'note.second', 'heading.below']);
    expect(tester.getSize(find.byType(NoteRegion).first).height, 0);
    expect(await read(first: 'It was not saved.'), empty);
    expect(await read(second: 'It was not saved.'), empty);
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

  testWidgets('an empty region takes no width in a row that wraps, and a note takes its own line', (tester) async {
    Future<Offset> after(Widget? child) async {
      await pumpDesign(
        tester,
        SizedBox(
          width: 300,
          child: Wrap(
            children: [
              const SizedBox(width: 60, height: 20),
              NoteRegion(id: 'a', child: child),
              const SizedBox(key: ValueKey('after'), width: 60, height: 20),
            ],
          ),
        ),
      );
      return tester.getTopLeft(find.byKey(const ValueKey('after'))) - tester.getTopLeft(find.byType(Wrap));
    }

    expect(await after(null), const Offset(60, 0));
    expect((await after(const Note('It was not saved.'))).dy, greaterThan(20));
  });

  testWidgets('a field without a note is only as wide as its well', (tester) async {
    await pumpDesign(
      tester,
      ArcadeNumberField(id: 'every', label: 'Every', hideLabel: true, value: '1', onChanged: (_) {}),
    );
    expect(tester.getSize(find.byType(ArcadeNumberField)).width, 76);
  });
}
