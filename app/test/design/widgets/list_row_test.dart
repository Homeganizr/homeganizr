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

  testWidgets('a handle moves its row with the arrow keys', (tester) async {
    final moves = <int>[];
    await pumpDesign(tester, HandleKey(id: 'garage', label: 'Move Garage', onMove: moves.add));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(moves, [-1, 1]);
    expect(tester.getSemantics(byId('handle.garage')), isSemantics(label: 'Move Garage'));
  });
}
