import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  Widget state() => EmptyState(
    'No tasks match',
    icon: ArcadeIcons.tasks,
    text: 'Try another word, or clear the filters to see every task.',
    action: ArcadeButton(id: 'show', label: 'Show every task', size: ButtonSize.sm, onPressed: () {}),
  );

  testWidgets('it offers a way back', (tester) async {
    await pumpDesign(tester, state());
    expect(find.text('No tasks match'), findsOneWidget);
    expect(byId('button.show'), findsOneWidget);
    expect(lookOf(tester, find.byType(EmptyState)).dashed, isTrue);
  });

  for (final width in [200.0, 320.0, 400.0, 900.0]) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets('it fits beside another one at ${width}px and text x$textScale', (tester) async {
        await pumpDesign(
          tester,
          // Two of the same height: a height that is asked before the layout must count each line.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: state()),
                const Expanded(child: EmptyState('Nothing planned for today')),
              ],
            ),
          ),
          size: Size(width * 2, 900),
          textScale: textScale,
          scrolls: true,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('in a taller box its parts share the room, and alone it is as tall as its content', (tester) async {
    Future<List<double>> pump(double? height) async {
      await pumpDesign(
        tester,
        SizedBox(
          width: 400,
          height: height,
          child: const EmptyState('Nothing planned', text: 'The house can look after itself.', icon: ArcadeIcons.house),
        ),
      );
      final top = tester.getTopLeft(find.byType(EmptyState)).dy;
      return [
        for (final part in [
          find.byType(ArcadeIcon),
          find.text('Nothing planned'),
          find.text('The house can look after itself.'),
        ])
          tester.getTopLeft(part).dy - top,
        tester.getSize(find.byType(EmptyState)).height,
      ];
    }

    final alone = await pump(null);
    final tall = await pump(alone.last + 30);
    expect(tall[0], alone[0]);
    expect(tall[1], alone[1] + 10);
    expect(tall[2], alone[2] + 20);
  });
}
