import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  Widget opener(
    Future<void> Function() onConfirm, [
    void Function(bool)? onAnswer,
    String text = 'This cannot be undone.',
  ]) => Builder(
    builder: (context) => ArcadeButton(
      id: 'open',
      label: 'Open',
      onPressed: () async {
        final answer = await showConfirmation(
          context,
          id: 'delete',
          barLabel: 'Delete task',
          title: 'Delete this task?',
          text: text,
          keepLabel: 'Keep it',
          confirmLabel: 'Delete task',
          onConfirm: onConfirm,
          errorText: (_) => 'It could not be deleted.',
        );
        onAnswer?.call(answer);
      },
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  testWidgets('the focus goes to the safe key, stays inside, and goes back on Escape', (tester) async {
    bool? answered;
    await pumpDesign(tester, opener(() async => fail('confirmed'), (value) => answered = value));
    await open(tester);
    expect(tester.getSemantics(byId('dialog.delete')), isSemantics(label: 'Delete this task?', scopesRoute: true));
    expect(hasRing(tester, byId('button.delete.keep')), isTrue);
    await tab(tester);
    expect(hasRing(tester, byId('button.delete.confirm')), isTrue);
    await tab(tester);
    expect(hasRing(tester, byId('button.delete.keep')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(byId('dialog.delete'), findsNothing);
    expect(hasRing(tester, byId('button.open')), isTrue);
    expect(answered, isFalse);
  });

  testWidgets('two presses delete once, and Escape waits for the answer', (tester) async {
    var requests = 0;
    bool? answered;
    final answer = Completer<void>();
    await pumpDesign(
      tester,
      opener(() {
        requests++;
        return answer.future;
      }, (value) => answered = value),
    );
    await open(tester);
    await tester.tap(byId('button.delete.confirm'));
    await tester.tap(byId('button.delete.confirm'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 200));
    expect(requests, 1);
    expect(byId('dialog.delete'), findsOneWidget);
    answer.complete();
    await tester.pumpAndSettle();
    expect(byId('dialog.delete'), findsNothing);
    expect(answered, isTrue);
  });

  testWidgets('two presses before the next frame open one dialog, also from a navigator inside the page', (
    tester,
  ) async {
    for (final nested in [false, true]) {
      final answers = <bool>[];
      final key = opener(() async {}, answers.add);
      await pumpDesign(
        tester,
        nested
            ? Navigator(
                key: const ValueKey('inner'),
                onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (_, _, _) => Center(child: key)),
              )
            : key,
      );
      // With the keyboard: Flutter itself drops a second tap.
      await tab(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(byId('dialog.delete'), findsOneWidget);
      expect(answers, [false]);
      await tester.tap(byId('button.delete.confirm'));
      await tester.pumpAndSettle();
      expect(byId('dialog.delete'), findsNothing);
      expect(answers, [false, true]);
      // It opens again.
      await open(tester);
      expect(byId('dialog.delete'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('on a phone it stands 20px from both sides, its slab beside it', (tester) async {
    Rect box() => tester.getRect(find.descendant(of: byId('dialog.delete'), matching: find.byType(Face)).first);
    await pumpDesign(tester, opener(() async {}), size: const Size(375, 812));
    await open(tester);
    expect((box().left, box().right), (20, 355));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pumpDesign(tester, opener(() async {}), size: const Size(1280, 800));
    await open(tester);
    expect((box().left, box().right), (416, 856));
  });

  testWidgets('each line of its text is a paragraph, 10px from the one before', (tester) async {
    await pumpDesign(tester, opener(() async {}, null, 'It is gone then.\nThis cannot be undone.'));
    await open(tester);
    Rect at(String text) => tester.getRect(find.widgetWithText(DialogText, text));
    expect(at('This cannot be undone.').top - at('It is gone then.').bottom, 10);
  });

  testWidgets('when it fails the dialog stays and says so', (tester) async {
    await pumpDesign(tester, opener(() async => throw StateError('no')));
    await open(tester);
    await tester.tap(byId('button.delete.confirm'));
    await tester.pumpAndSettle();
    expect(find.text('It could not be deleted.'), findsOneWidget);
  });

  testWidgets('a press beside it does nothing', (tester) async {
    await pumpDesign(tester, opener(() async {}));
    await open(tester);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(byId('dialog.delete'), findsOneWidget);
  });

  testWidgets('large text on a small phone scrolls', (tester) async {
    await pumpDesign(tester, opener(() async {}), size: const Size(320, 480), textScale: 2);
    await open(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a note without words takes no room, and stands 10px under the text when it has some', (tester) async {
    Widget dialog(NoteRegion? note) => Builder(
      builder: (context) => ArcadeDialog(
        id: 'delete',
        barLabel: 'Delete task',
        title: 'Delete this task?',
        note: note,
        children: const [DialogText('This cannot be undone.')],
      ),
    );
    await pumpDesign(tester, dialog(null));
    final height = tester.getSize(find.byType(ArcadeDialog)).height;
    await pumpDesign(tester, dialog(const NoteRegion(id: 'a', gap: 10)));
    expect(tester.getSize(find.byType(ArcadeDialog)).height, height);
    await pumpDesign(tester, dialog(const NoteRegion(id: 'a', gap: 10, child: Note('It could not be deleted.'))));
    final text = tester.getBottomLeft(find.byType(DialogText)).dy;
    expect(tester.getTopLeft(find.byType(Note)).dy, text + 10);
  });

  testWidgets('an open confirmation is as high as the same dialog in the page', (tester) async {
    await pumpDesign(tester, opener(() async {}));
    await open(tester);
    final height = tester.getSize(find.byType(ArcadeDialog)).height;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pumpDesign(
      tester,
      ArcadeDialog(
        id: 'sample',
        barLabel: 'Delete task',
        title: 'Delete this task?',
        actions: [
          ArcadeButton(id: 'a', label: 'Keep it', onPressed: () {}),
          ArcadeButton(id: 'b', label: 'Delete task', onPressed: () {}),
        ],
        children: const [DialogText('This cannot be undone.')],
      ),
    );
    expect(tester.getSize(find.byType(ArcadeDialog)).height, height);
  });
}
