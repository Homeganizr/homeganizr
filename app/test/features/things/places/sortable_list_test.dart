import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/places/sortable_list.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design/support.dart';

void main() {
  setUpAll(loadFonts);

  final scroll = ScrollController();
  late List<(List<String>, String, String)> drops;
  late List<(String, PlaceMove)> moves;

  /// The list in a page of 400px that scrolls.
  Future<void> show(WidgetTester tester, List<String> names) async {
    tester.view
      ..physicalSize = const Size(375, 400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: arcadeTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PageScroll(
            controller: scroll,
            child: Column(
              children: [
                SortableList(
                  places: [for (final name in names) Place(id: name, name: name, parentId: 'home')],
                  onMove: (place, move) => moves.add((place.id, move)),
                  onDrop: (seen, moved, target) => drops.add((seen, moved, target)),
                  row: (place, handle, {required lifted}) =>
                      ArcadeRow(id: place.id, name: place.name, leading: handle, dense: true, lit: lifted),
                ),
                const SizedBox(height: 900),
              ],
            ),
          ),
        ),
      ),
    );
  }

  setUp(() {
    drops = [];
    moves = [];
  });

  double top(WidgetTester tester, String row) => tester.getTopLeft(byId('row.$row')).dy;

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('a row dragged by its handle follows the ${kind.name}, the others make room, the page stays', (
      tester,
    ) async {
      await show(tester, ['a', 'b', 'c']);
      final before = [for (final row in 'abc'.split('')) top(tester, row)];
      final drag = await tester.startGesture(tester.getCenter(byId('handle.a')), kind: kind);
      await drag.moveBy(const Offset(0, 40));
      await drag.moveBy(const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(top(tester, 'a'), before[0] + 80);
      expect(top(tester, 'b'), before[0]);
      expect(top(tester, 'c'), before[2]);
      expect(drops, isEmpty);
      expect(scroll.offset, 0);
      await drag.up();
      await tester.pumpAndSettle();
      expect(drops.single.$1, ['a', 'b', 'c']);
      expect((drops.single.$2, drops.single.$3), ('a', 'b'));
    });
  }

  testWidgets('a finger on the rest of the row scrolls the page', (tester) async {
    await show(tester, ['a', 'b', 'c']);
    await tester.drag(find.text('b'), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(50));
    expect(drops, isEmpty);
  });

  testWidgets('near the edge of the window the page scrolls, and the row stays under the pointer', (tester) async {
    await show(tester, [for (var i = 0; i < 12; i++) 'r$i']);
    final drag = await tester.startGesture(tester.getCenter(byId('handle.r0')), kind: PointerDeviceKind.touch);
    await drag.moveTo(const Offset(28, 390));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.offset, greaterThan(20));
    expect(tester.getCenter(byId('handle.r0')).dy, moreOrLessEquals(390, epsilon: 4));
    await drag.up();
    await tester.pumpAndSettle();
    expect(drops.single.$2, 'r0');
  });

  testWidgets('a press without a movement, a drop on its own spot, and Escape drop nothing', (tester) async {
    await show(tester, ['a', 'b', 'c']);
    await tester.tap(byId('handle.a'));
    await tester.timedDrag(byId('handle.a'), const Offset(0, 12), const Duration(milliseconds: 50));
    final before = top(tester, 'a');
    final drag = await tester.startGesture(tester.getCenter(byId('handle.a')), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, 100));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(top(tester, 'a'), before);
    await drag.up();
    await tester.pumpAndSettle();
    expect(drops, isEmpty);
  });

  testWidgets('a change from elsewhere does not move the rows during a drag; the drop tells what was seen', (
    tester,
  ) async {
    await show(tester, ['a', 'b', 'c']);
    final before = top(tester, 'c');
    final drag = await tester.startGesture(tester.getCenter(byId('handle.a')), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, 70));
    await tester.pumpAndSettle();
    await show(tester, ['c', 'new', 'b', 'a']);
    await tester.pumpAndSettle();
    expect(top(tester, 'c'), before);
    expect(byId('row.new'), findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(drops.single.$1, ['a', 'b', 'c']);
    expect(byId('row.new'), findsOneWidget);
  });

  testWidgets('a dragged row that is deleted elsewhere ends the drag', (tester) async {
    await show(tester, ['a', 'b', 'c']);
    final drag = await tester.startGesture(tester.getCenter(byId('handle.a')), kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, 70));
    await tester.pump();
    await show(tester, ['b', 'c']);
    await drag.moveBy(const Offset(0, 10));
    await drag.up();
    await tester.pumpAndSettle();
    expect(drops, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the handle is a key too: the arrows, Home and End; its help says so', (tester) async {
    await show(tester, ['a', 'b', 'c']);
    await tab(tester);
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.home,
      LogicalKeyboardKey.end,
    ]) {
      await tester.sendKeyEvent(key);
    }
    expect(moves, [('a', PlaceMove.down), ('a', PlaceMove.up), ('a', PlaceMove.first), ('a', PlaceMove.last)]);
    final handle = tester.getSemantics(byId('handle.a'));
    expect(handle.label, 'Move a');
    expect(handle.hint, contains('up or down arrow'));
  });
}
