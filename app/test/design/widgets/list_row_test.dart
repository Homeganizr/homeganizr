import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('its name opens it, and its keys stand on one line', (tester) async {
    var opened = false;
    await pumpDesign(
      tester,
      SizedBox(
        width: 307,
        child: ArcadeRow(
          id: 'invite.noor',
          name: 'Noor',
          url: '/house',
          onOpen: () => opened = true,
          leading: const MemberMark('Noor'),
          tags: const [Tag('Invited')],
          keys: [
            ArcadeButton(id: 'again', label: 'Send again', size: ButtonSize.sm, onPressed: () {}),
            ArcadeButton(id: 'withdraw', label: 'Withdraw', size: ButtonSize.sm, onPressed: () {}),
          ],
        ),
      ),
    );
    await tester.tap(byId('link.invite.noor'));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
    expect(tester.getTopLeft(byId('button.again')).dy, tester.getTopLeft(byId('button.withdraw')).dy);
  });

  testWidgets('it is read line by line, then its keys, when the keys stand beside the lines', (tester) async {
    await pumpDesign(
      tester,
      SizedBox(
        width: 888,
        child: ArcadeRow(
          id: 'device.mac',
          name: 'Chrome on Mac',
          tags: const [Tag('Signed in')],
          lines: const ['Last used 24 December'],
          keys: [ArcadeButton(id: 'remove', label: 'Remove', size: ButtonSize.sm, tallTarget: true, onPressed: () {})],
        ),
      ),
    );
    expect(
      tester.getTopLeft(byId('button.remove')).dy,
      lessThan(tester.getBottomLeft(find.text('Last used 24 December')).dy),
    );
    expect(
      tester.semantics.simulatedAccessibilityTraversal().map((node) => node.label).where((label) => label.isNotEmpty),
      ['Chrome on Mac', 'Signed in', 'Last used 24 December', 'Remove'],
    );
  });

  testWidgets('a handle moves its row with the arrow keys', (tester) async {
    final moves = <int>[];
    await pumpDesign(tester, HandleKey(id: 'garage', label: 'Move Garage', onMove: moves.add));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(moves, [-1, 1]);
    expect(tester.getSemantics(byId('handle.garage')), isSemantics(label: 'Move Garage'));
  });

  testWidgets('the mark of an invite stands beside the name, above its lines', (tester) async {
    double markTop() => tester.getTopLeft(find.byType(MemberMark)).dy - tester.getTopLeft(find.byType(ArcadeRow)).dy;
    for (final dashed in [true, false]) {
      await pumpDesign(
        tester,
        SizedBox(
          width: 400,
          child: ArcadeRow(
            id: 'noor',
            name: 'Noor',
            dashed: dashed,
            leading: const MemberMark('Noor'),
            lines: const ['noor@example.test', 'Link good until Wed 9 Dec'],
          ),
        ),
      );
      expect(markTop(), dashed ? 12 : greaterThan(16));
    }
  });

  testWidgets('a list says that it is one, with each of its rows', (tester) async {
    await pumpDesign(
      tester,
      const RowList(
        children: [
          ArcadeRow(id: 'sam', name: 'Sam'),
          ArcadeRow(id: 'vera', name: 'Vera'),
        ],
      ),
    );
    final list = tester.getSemantics(find.byType(RowList));
    expect(list.role, SemanticsRole.list);
    final roles = <SemanticsRole>[];
    list.visitChildren((row) {
      roles.add(row.role);
      return true;
    });
    expect(roles, [SemanticsRole.listItem, SemanticsRole.listItem]);
    expect(tester.getTopLeft(byId('row.vera')).dy - tester.getBottomLeft(byId('row.sam')).dy, 10);
  });

  testWidgets('the name of a place opens it over the whole room up to its keys', (tester) async {
    var opened = 0;
    await pumpDesign(
      tester,
      SizedBox(
        width: 400,
        child: ArcadeRow(
          id: 'attic',
          name: 'Attic',
          url: '/things/attic',
          onOpen: () => opened++,
          dense: true,
          keys: const [SizedBox(width: 36)],
        ),
      ),
    );
    final name = tester.getRect(byId('link.attic'));
    expect(name.width, 400 - 4 - 8 - 10 - 8 - 36 - ArcadeDepth.sm);
    await tester.tapAt(name.centerRight - const Offset(4, 0));
    expect(opened, 1);
  });

  testWidgets('the room for the finger around a found name moves no line', (tester) async {
    await pumpDesign(
      tester,
      SizedBox(
        width: 400,
        child: ArcadeRow(id: 'a', name: 'Shelf', url: '/a', onOpen: () {}, lines: const ['Home › Shelf']),
      ),
    );
    expect(tester.getSize(find.byType(ArcadeRow)).height, moreOrLessEquals(70.5, epsilon: 0.6));
    expect(tester.getSize(byId('link.a')).height, greaterThan(32));
  });
}
