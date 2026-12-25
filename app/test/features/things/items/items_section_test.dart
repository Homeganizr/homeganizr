import 'package:dio/dio.dart' show DioException;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'entries.dart' as sent;
import 'support.dart';

const _items = 'GET /api/v1/places/garage/items';

/// Five items, two for each page. Answers the cursors that were asked for.
List<Object?> serveFive(Core core) {
  final cursors = <Object?>[];
  final all = [for (var n = 1; n <= 5; n++) sent.item('Box$n')];
  core.server.handlers[_items] = (request) {
    final cursor = request.queryParameters['cursor'];
    cursors.add(cursor);
    final from = int.parse(cursor as String? ?? '0');
    return json(200, sent.page(all.skip(from).take(2).toList(), next: from + 2 < all.length ? '${from + 2}' : null));
  };
  return cursors;
}

void main() {
  setUpAll(loadFonts);

  Finder within(String row, String text) => find.descendant(of: byId('row.$row'), matching: find.text(text));
  late final section = byId('section.items');

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    itemsTest('rows show the name, the date, the minimum and the count, on the $name', size: size, (core) async {
      core.server.handlers[_items] = (_) => json(
        200,
        sent.page([sent.item('Bulbs', quantity: 1234, minimum: 3, expires: '2000-02-01'), sent.item('Drill')]),
      );
      await openApp(core, '/things/garage', me: member());
      expect(linksIn(core.tester, section), ['Bulbs', 'Drill', 'Add item']);
      expect(within('bulbs', 'Expired Tue 1 Feb 2000 · Keep at least 3'), findsOneWidget);
      expect(within('bulbs', '1,234'), findsOneWidget);
      expect(core.tester.getSemantics(byId('quantity.bulbs')).label, 'Quantity of Bulbs');
      // Not counted: no number and no keys.
      expect(byId('quantity.drill'), findsNothing);
      expectWordsApart(core.tester, within: section);
    });
  }

  itemsTest('the name of an item takes all the room of its row', (core) async {
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Drill')]));
    await openApp(core, '/things/garage', me: member());
    final row = core.tester.getRect(byId('row.drill'));
    expect(row.right - core.tester.getRect(byId('link.drill')).right, closeTo(14, 1));
  });

  itemsTest('a name opens its item, and "Add item" a new one in this place', (core) async {
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Drill')]));
    final router = await openApp(core, '/things/garage', me: member());
    await core.tester.tap(byId('link.drill'));
    await core.wait();
    expect(addressOf(router), '/things/items/drill');
    router.go('/things/garage');
    await core.wait();
    await core.tester.tap(byId('link.items.add'));
    await core.wait();
    expect(addressOf(router), '/things/items/new?place=garage');
  });

  itemsTest('on the computer "Add item" can be left to the head of the page', addOnPhoneOnly: true, (core) async {
    core.server.handlers[_items] = (_) => json(200, sent.page([]));
    await openApp(core, '/things/garage', me: member());
    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(byId('link.items.add'), findsNothing);
  });

  itemsTest('loading, then a refusal with "Try again", which sends one request for two presses', (core) async {
    final held = Held();
    core.server.handlers[_items] = held.call;
    await openApp(core, '/things/garage', me: member());
    expect(byId('loading.items'), findsOneWidget);
    held.answerAll(() => refusal(403, 'no'));
    await core.wait();
    expect(find.text('Server words.'), findsOneWidget);
    final before = core.server.count(_items);
    await core.tester.tap(byId('button.items.retry'));
    await core.tester.tap(byId('button.items.retry'));
    await core.wait();
    expect(core.server.count(_items), before + 1);
    held.answerAll(() => json(200, sent.page([sent.item('Drill')])));
    await core.wait();
    expect(find.text('Drill'), findsOneWidget);
  });

  itemsTest('it follows the live events, and says above the list when a later read failed', (core) async {
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Drill')]));
    await openApp(core, '/things/garage', me: member());
    for (final (index, event) in ['items.changed', 'places.changed', 'household.changed'].indexed) {
      core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Drill'), sent.item('New$index')]));
      core.socket.say(event);
      await core.wait();
      expect(find.text('New$index'), findsOneWidget, reason: event);
    }
    core.server.handlers[_items] = (_) => refusal(409, 'not_now');
    core.socket.say('items.changed');
    await core.wait();
    expect(find.descendant(of: byId('note.items'), matching: find.text('Server words.')), findsOneWidget);
    expect(find.text('Drill'), findsOneWidget);
  });

  itemsTest('a marked item on a later page is read, shown, marked and focused', (core) async {
    final cursors = serveFive(core);
    core.server.handlers['GET /api/v1/items/box5'] = (_) => json(200, sent.detail(sent.item('Box5')));
    await openApp(core, '/things/garage?mark=box5', me: member());
    await core.wait();
    expect(cursors.skip(cursors.length - 3), [null, '2', '4']);
    expect(core.tester.getSemantics(byId('link.box5')), isSemantics(isFocused: true, hint: 'Highlighted'));
    expect(lookOf(core.tester, byId('row.box5')).edge, colors.stateLit);
    expect(lookOf(core.tester, byId('row.box1')).edge, colors.borderLine);
  });

  itemsTest('a mark that arrives when the list is on screen reads further', (core) async {
    serveFive(core);
    core.server.handlers['GET /api/v1/items/box4'] = (_) => json(200, sent.detail(sent.item('Box4')));
    final router = await openApp(core, '/things/garage', me: member());
    expect(find.text('Box4'), findsNothing);
    router.go('/things/garage?mark=box4');
    await core.wait();
    await core.wait();
    expect(isFocused(core.tester, 'link.box4'), isTrue);
  });

  itemsTest('a marked item that is not here any more does not read the whole list', (core) async {
    final cursors = serveFive(core);
    core.server.handlers['GET /api/v1/items/gone'] = (_) => refusal(404, 'item_not_found');
    await openApp(core, '/things/garage?mark=gone', me: member());
    await core.wait();
    expect(cursors.toSet(), {null});
    expect(find.text('Box1'), findsOneWidget);
  });

  itemsTest('when the row with the focus leaves, its neighbour takes it, and the heading after the last', (core) async {
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Drill'), sent.item('Saw')]));
    await openApp(core, '/things/garage', me: member());
    await tabTo(core.tester, 'link.drill');
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Saw')]));
    core.socket.say('items.changed');
    await core.wait();
    expect(isFocused(core.tester, 'link.saw'), isTrue);
    core.server.handlers[_items] = (_) => json(200, sent.page([]));
    core.socket.say('items.changed');
    await core.wait();
    expect(isFocused(core.tester, 'heading.page'), isTrue);
  });

  itemsTest('"Show more" reads the next page once for two presses, and gives the focus to its first row', (core) async {
    final cursors = serveFive(core);
    await openApp(core, '/things/garage', me: member());
    expect(find.text('Box3'), findsNothing);
    cursors.clear();
    await core.tester.tap(byId('button.items.more'));
    await core.tester.tap(byId('button.items.more'));
    await core.wait();
    expect(cursors, [null, '2']);
    expect(find.text('Box4'), findsOneWidget);
    // A live change does not shorten the list.
    core.socket.say('items.changed');
    await core.wait();
    expect(find.text('Box4'), findsOneWidget);
    await tabTo(core.tester, 'button.items.more');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(byId('button.items.more'), findsNothing);
    expect(isFocused(core.tester, 'link.box5'), isTrue);
  });

  itemsTest('when "Show more" is not the place of the keyboard any more, the focus stays', (core) async {
    final held = Held();
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Box1')], next: '1'));
    await openApp(core, '/things/garage', me: member());
    core.server.handlers[_items] = held.call;
    await core.tester.tap(byId('button.items.more'));
    await core.wait();
    await tabTo(core.tester, 'link.items.add');
    held.answer(json(200, sent.page([sent.item('Box1')], next: '1')));
    await core.wait();
    held.answer(json(200, sent.page([sent.item('Box2')])));
    await core.wait();
    expect(find.text('Box2'), findsOneWidget);
    expect(isFocused(core.tester, 'link.items.add'), isTrue);
  });

  itemsTest('a page that could not be read is said beside "Show more", which tries again', (core) async {
    core.server.handlers[_items] = (request) => request.queryParameters['cursor'] == null
        ? json(200, sent.page([sent.item('Box1')], next: '1'))
        : throw DioException.connectionError(requestOptions: request, reason: 'offline');
    await openApp(core, '/things/garage', me: member());
    await core.tester.tap(byId('button.items.more'));
    // The app tries twice more by itself.
    await core.wait(const Duration(seconds: 1));
    await core.wait(const Duration(seconds: 2));
    const words = 'The list could not be read further. Try again in a moment.';
    expect(find.descendant(of: byId('note.items.more'), matching: find.text(words)), findsOneWidget);
    expect(byId('button.items.retry'), findsNothing);
    serveFive(core);
    await core.tester.tap(byId('button.items.more'));
    await core.wait();
    expect(find.text(words), findsNothing);
    expect(find.text('Box4'), findsOneWidget);
  });

  itemsTest('the section is a named region that holds a list', (core) async {
    core.server.handlers[_items] = (_) => json(200, sent.page([sent.item('Drill')]));
    await openApp(core, '/things/garage', me: member());
    expect(core.tester.getSemantics(section).getSemanticsData().role, SemanticsRole.region);
    expect(core.tester.getSemantics(section).label, 'Things here');
  });
}
