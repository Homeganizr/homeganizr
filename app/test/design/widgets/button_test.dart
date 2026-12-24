import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  final button = find.byType(ArcadeButton);

  final faces = {
    ButtonVariant.primary: (colors.actionFace, colors.actionFace, false, 14.0),
    ButtonVariant.secondary: (colors.surfaceCard, colors.stateLit, false, 14.0),
    ButtonVariant.quiet: (colors.surfaceKey, colors.borderKey, false, 14.0),
    ButtonVariant.discard: (colors.surfacePage, colors.textFaint, true, 14.0),
  };
  for (final MapEntry(key: variant, value: (_, edge, dashed, _)) in faces.entries) {
    testWidgets('${variant.name} stands 4px on its slab', (tester) async {
      await pumpDesign(tester, ArcadeButton(id: 'a', label: 'Save', variant: variant, onPressed: () {}));
      final look = lookOf(tester, button);
      expect(look.edge, edge);
      expect(look.dashed, dashed);
      expect(look.shift, Offset.zero);
      expect(look.shadows.last.offset, const Offset(ArcadeDepth.md, ArcadeDepth.md));
      expect(tester.getSize(button).height, 44);
    });
  }

  testWidgets('small is 34px high on a slab of 3px, large is 52px high', (tester) async {
    await pumpDesign(tester, ArcadeButton(id: 'a', label: 'Save', size: ButtonSize.sm, onPressed: () {}));
    expect(tester.getSize(button).height, 34);
    expect(lookOf(tester, button).shadows.last.offset, const Offset(ArcadeDepth.sm, ArcadeDepth.sm));
    await pumpDesign(tester, ArcadeButton(id: 'a', label: 'Save', size: ButtonSize.lg, onPressed: () {}));
    expect(tester.getSize(button).height, 52);
  });

  testWidgets('a disabled one and a busy one sit flush, without a slab', (tester) async {
    for (final sample in [
      const ArcadeButton(id: 'a', label: 'Save', onPressed: null),
      ArcadeButton(id: 'a', label: 'Save', busy: true, onPressed: () {}),
    ]) {
      await pumpDesign(tester, sample);
      expect(lookOf(tester, button).shift, const Offset(4, 4));
      expect(lookOf(tester, button).shadows, isEmpty);
      expect(lookOf(tester, button).edge, colors.borderLine);
      expect(tester.getSemantics(byId('button.a')), isSemantics(isButton: true, isEnabled: false));
    }
  });

  testWidgets('a block one fills its width', (tester) async {
    await pumpDesign(
      tester,
      SizedBox(
        width: 300,
        child: ArcadeButton(id: 'a', label: 'Save', block: true, onPressed: () {}),
      ),
    );
    expect(tester.getSize(find.byType(Face)).width, 300);
  });

  testWidgets('it draws its icon', (tester) async {
    await pumpDesign(tester, ArcadeButton(id: 'a', label: 'House', icon: ArcadeIcons.house, onPressed: () {}));
    expect(find.byType(ArcadeIcon), findsOneWidget);
  });

  testWidgets('a link is a link, with an address, and opens with Enter only', (tester) async {
    var opened = 0;
    await pumpDesign(tester, ArcadeButton.link(id: 'house', label: 'House', url: '/house', onPressed: () => opened++));
    expect(tester.getSemantics(byId('link.house')), isSemantics(label: 'House', isLink: true));
    expect(tester.getSemantics(byId('link.house')).linkUrl, Uri.parse('/house'));
    await tab(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(opened, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
  });

  testWidgets('a long label wraps inside the button', (tester) async {
    await pumpDesign(
      tester,
      SizedBox(
        width: 160,
        child: ArcadeButton(id: 'a', label: 'Show every task of the house', onPressed: () {}),
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Face)).height, greaterThan(60));
  });

  testWidgets('a square one is 40 by 34px, whatever its sign', (tester) async {
    for (final sign in ['−', '+']) {
      await pumpDesign(
        tester,
        ArcadeButton(
          id: 'more',
          label: sign,
          semanticLabel: 'One more',
          square: true,
          size: ButtonSize.sm,
          onPressed: () {},
        ),
      );
      expect(tester.getSize(button), const Size(40, 34));
      expect(tester.getSemantics(byId('button.more')), isSemantics(label: 'One more', isButton: true));
    }
  });

  testWidgets('a square key that opens and closes is narrower than one that counts', (tester) async {
    for (final (expanded, width) in [(null, 40.0), (true, 36.0)]) {
      await pumpDesign(
        tester,
        ArcadeButton(id: 'a', label: '−', square: true, size: ButtonSize.sm, expanded: expanded, onPressed: () {}),
      );
      expect(tester.getSize(find.byType(ArcadeButton)).width, width);
    }
  });
}
