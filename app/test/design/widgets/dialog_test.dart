import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  Widget opener(Future<void> Function() onConfirm, [void Function(bool)? onAnswer]) => Builder(
    builder: (context) => ArcadeButton(
      id: 'open',
      label: 'Open',
      onPressed: () async {
        final answer = await showConfirmation(
          context,
          id: 'delete',
          barLabel: 'Delete task',
          title: 'Delete this task?',
          text: 'This cannot be undone.',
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
}
