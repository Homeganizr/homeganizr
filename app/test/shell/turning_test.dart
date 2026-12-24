import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../features/support.dart';
import '../features/tasks/editor/editor.dart' show Editor;
import '../features/things/places/entries.dart' show house, listPlaces, typeIn, valueOf;

/// A tablet that is turned gets the layout of a computer, and back.
void main() {
  setUpAll(loadFonts);

  const upright = Size(834, 1210);
  const lying = Size(1210, 834);

  Future<void> turn(Core core, Size size) async {
    core.tester.view.physicalSize = size;
    await core.wait();
  }

  double scrolled(Core core) => core.tester
      .state<ScrollableState>(find.descendant(of: find.byType(PageScroll), matching: find.byType(Scrollable)).first)
      .position
      .pixels;

  screenTest('an item keeps what is typed and the open choice of a place', size: upright, (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things/items/new?place=garage', me: member());
    await typeIn(core.tester, 'item.name', 'Drill');
    await typeIn(core.tester, 'item.quantity', '4');
    await typeIn(core.tester, 'item.expiry', '31/');
    await turn(core, lying);
    expect(valueOf(core.tester, 'item.name'), 'Drill');
    expect(valueOf(core.tester, 'item.quantity'), '4');
    expect(valueOf(core.tester, 'item.expiry'), '31/');
    await core.tester.ensureVisible(byId('button.item.place'));
    await core.tester.tap(byId('button.item.place'));
    await core.wait();
    await typeIn(core.tester, 'picker.find', 'cup');
    await turn(core, const Size(1100, 834));
    await turn(core, upright);
    expect(byId('dialog.picker'), findsOneWidget);
    expect(valueOf(core.tester, 'picker.find'), 'cup');
    await core.tester.tap(byId('button.picker.cancel'));
    await core.wait();
    expect(valueOf(core.tester, 'item.expiry'), '31/');
  });

  screenTest('a task keeps what is typed', size: upright, (core) async {
    await core.openEditor();
    await core.type('title', 'Mow');
    await core.type('notes', 'The back too.');
    await core.type('date', '31/');
    await turn(core, lying);
    expect((core.typed('title'), core.typed('notes'), core.typed('date')), ('Mow', 'The back too.', '31/'));
    await turn(core, upright);
    expect((core.typed('title'), core.typed('notes'), core.typed('date')), ('Mow', 'The back too.', '31/'));
  });

  screenTest('a place keeps the name of the next one inside it', size: upright, (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things/garage', me: member());
    await typeIn(core.tester, 'place.new', 'Bench');
    await turn(core, lying);
    expect(valueOf(core.tester, 'place.new'), 'Bench');
    await turn(core, upright);
    expect(valueOf(core.tester, 'place.new'), 'Bench');
  });

  screenTest('the page of a list keeps its place', size: upright, (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, [
      house.first,
      for (var i = 0; i < 40; i++) {'id': 'room$i', 'name': 'Room $i', 'parent_id': 'home'},
    ]);
    await openApp(core, '/things', me: member());
    await core.tester.drag(find.byType(PageScroll), const Offset(0, -900));
    await core.wait();
    final before = scrolled(core);
    expect(before, greaterThan(300));
    await turn(core, lying);
    expect(scrolled(core), before);
    await turn(core, upright);
    expect(scrolled(core), before);
  });
}
