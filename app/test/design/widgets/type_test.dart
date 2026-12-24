import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('a heading has the level of its look, or the one that is given', (tester) async {
    await pumpDesign(
      tester,
      const Column(
        children: [
          Heading('Now', look: HeadingLook.mega, id: 'page'),
          Heading('Still open', look: HeadingLook.h2, level: 3, id: 'open'),
          Heading('Only looks like one', look: HeadingLook.h3, level: 0),
        ],
      ),
    );
    expect(tester.getSemantics(byId('heading.page')).headingLevel, 1);
    expect(tester.getSemantics(byId('heading.open')).headingLevel, 3);
    expect(tester.getSemantics(find.text('Only looks like one')), isSemantics(isHeader: false));
  });

  testWidgets('a small label is drawn in capitals and read as it is written', (tester) async {
    await pumpDesign(tester, const SmallLabel('From earlier days'));
    expect(find.text('FROM EARLIER DAYS'), findsOneWidget);
    expect(find.bySemanticsLabel('From earlier days'), findsOneWidget);
  });

  testWidgets('a text takes exactly the height of its lines', (tester) async {
    const type = ArcadeType(colors);
    await pumpDesign(tester, ArcadeText('Small', style: type.small));
    expect(tester.getSize(find.byType(ArcadeText)).height, 21);
    await pumpDesign(tester, SizedBox(width: 90, child: ArcadeText('Wipe the fridge shelves', style: type.small)));
    expect(tester.getSize(find.byType(ArcadeText)).height, 42);
  });

  testWidgets('the wordmark is read as one word', (tester) async {
    await pumpDesign(tester, const Logo());
    expect(find.bySemanticsLabel('Homeganizr'), findsOneWidget);
  });

  testWidgets('a text that wraps keeps the height of each of its lines', (tester) async {
    const type = ArcadeType(colors);
    final styles = [
      for (final height in [0.95, 1.0, 1.05, 1.15, 1.2, 1.3, 1.35, 1.4, 1.45, 1.5])
        for (final size in [11.0, 12.0, 13.0, 14.0, 15.0, 16.0, 17.0, 18.0, 20.0, 28.0, 44.0]) ...[
          type.text(size, height: height),
          type.display(size, height: height),
          type.pixel(size, height: height),
        ],
    ];
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final lines in [1, 2, 3, 5]) {
        await pumpDesign(
          tester,
          Column(children: [for (final style in styles) ArcadeText(List.filled(lines, 'Hg').join('\n'), style: style)]),
          size: const Size(400, 100000),
          textScale: scale,
        );
        for (final text in find.byType(ArcadeText).evaluate()) {
          final style = (text.widget as ArcadeText).style;
          final line = style.fontSize! * scale * style.height!;
          expect(
            text.size!.height,
            closeTo(line * lines, 0.5 * lines + 0.5),
            reason: '$lines lines of ${style.fontFamily} ${style.fontSize} x $scale, height ${style.height}',
          );
        }
      }
    }
  });

  testWidgets('the letters stand where a browser puts them', (tester) async {
    const type = ArcadeType(colors);
    // Below the top of the box: measured in Chromium on the React app's own styles.
    for (final (style, baseline) in [
      (type.logo(20), 17.0),
      (type.h2, 18.0),
      (type.taskTitle, 16.0),
      (type.text(13, height: 1, bold: true), 10.0),
      (type.body, 17.0),
    ]) {
      await pumpDesign(tester, ArcadeText('Hg', style: style));
      final box = tester.renderObject<RenderBox>(find.byType(ArcadeText));
      final letters = tester.renderObject<RenderBox>(find.byType(RichText));
      final top = letters.localToGlobal(Offset.zero, ancestor: box).dy;
      expect(top + letters.getDryBaseline(letters.constraints, TextBaseline.alphabetic)!, closeTo(baseline, 0.01));
    }
  });
}
