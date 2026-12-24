import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  testWidgets('two presses send one request, before and after the control shows busy', (tester) async {
    final guard = OnceGuard();
    addTearDown(guard.dispose);
    var requests = 0;
    var answer = Completer<void>();
    await pumpDesign(
      tester,
      ListenableBuilder(
        listenable: guard,
        builder: (context, _) => ArcadeButton(
          id: 'save',
          label: 'Save',
          busy: guard.busy,
          onPressed: () => unawaited(
            guard.run(() {
              requests++;
              return answer.future;
            }),
          ),
        ),
      ),
    );

    // No frame between the two: the button does not know yet that it is busy.
    await tester.tap(find.byType(ArcadeButton));
    await tester.tap(find.byType(ArcadeButton));
    expect(requests, 1);
    await tester.pump();
    await tester.tap(find.byType(ArcadeButton));
    expect(requests, 1);

    answer.complete();
    await tester.pumpAndSettle();
    answer = Completer()..complete();
    await tester.tap(find.byType(ArcadeButton));
    expect(requests, 2);
    await tester.pumpAndSettle();
  });

  test('it answers whether the work ran, passes an error on, and is free again after it', () async {
    final guard = OnceGuard();
    final fails = expectLater(guard.run(() async => throw StateError('no answer')), throwsStateError);
    expect(guard.busy, isTrue);
    expect(await guard.run(() async {}), isFalse);
    await fails;
    expect(guard.busy, isFalse);
    expect(await guard.run(() async {}), isTrue);
  });

  test('a screen may close while the work runs', () async {
    final guard = OnceGuard();
    final answer = Completer<void>();
    final run = guard.run(() => answer.future);
    guard.dispose();
    answer.complete();
    expect(await run, isTrue);
  });
}
