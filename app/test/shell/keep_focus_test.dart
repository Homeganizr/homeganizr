import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/shell.dart';

import '../design/support.dart';

void main() {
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

  test('the neighbours of a row are those after it, then those before it, the nearest first', () {
    const rows = ['a', 'b', 'c', 'd', 'e'];
    expect(neighboursOf(rows, 'c'), ['d', 'e', 'b', 'a']);
    expect(neighboursOf(rows, 'e'), ['d', 'c', 'b', 'a']);
    expect(neighboursOf(rows, 'x'), isEmpty);
  });
}
