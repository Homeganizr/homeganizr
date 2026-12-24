import 'package:flutter_test/flutter_test.dart';

import 'items/entries.dart' as sent;
import 'items/support.dart';

const _expiring = 'GET /api/v1/expiring-items';
const _low = 'GET /api/v1/low-items';
const _lowUrl = '/things/lists?tab=low';

final _milk = sent.located('Milk', expires: '2027-02-27', quantity: 1);
final _eggs = sent.located('Eggs', expires: '2027-03-01');
final _bulbs = sent.located('Bulbs', quantity: 2, minimum: 3);
final _fuses = sent.located('Fuses', quantity: 1, minimum: 5);

void main() {
  setUpAll(loadFonts);

  void serve(Core core) {
    core.server.handlers[_expiring] = (_) => json(200, sent.expiring([_milk, _eggs]));
    core.server.handlers[_low] = (_) => json(200, sent.low([_bulbs, _fuses]));
  }

  Finder within(String row, String text) => find.descendant(of: byId('row.$row'), matching: find.text(text));
  late final list = byId('section.list');

  /// What a screen reader was told.
  List<String> heard(Core core) => [for (final said in core.tester.takeAnnouncements()) said.message];

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    itemsTest('expiring soon says the date in words, the quantity and the path, on the $name', size: size, (
      core,
    ) async {
      serve(core);
      final router = await openApp(core, '/things/lists', me: member());
      expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Expiring soon');
      expect(linksIn(core.tester, list), ['Milk', 'Eggs']);
      expect(within('milk', 'Expired Sat 27 Feb'), findsOneWidget);
      expect(within('milk', 'Quantity: 1'), findsOneWidget);
      expect(within('milk', 'Home › Garage'), findsOneWidget);
      expect(within('eggs', 'Expires today, Mon 1 Mar'), findsOneWidget);
      expect(core.tester.getSemantics(byId('link.lists.expiring')), isSemantics(isSelected: true));
      expect(find.text('Only the first 200 are shown.'), findsNothing);
      expectWordsApart(core.tester, within: list);
      await core.tester.tap(byId('link.milk'));
      await core.wait();
      expect(addressOf(router), '/things/garage?mark=milk');
    });

    itemsTest('the tabs switch the list, and running low says the numbers in words, on the $name', size: size, (
      core,
    ) async {
      serve(core);
      final router = await openApp(core, '/things/lists', me: member());
      await core.tester.tap(byId('link.lists.low'));
      await core.wait();
      await core.wait();
      expect(addressOf(router), _lowUrl);
      expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Running low');
      expect(within('bulbs', '2 left, keep at least 3'), findsOneWidget);
      expect(within('bulbs', 'Home › Garage'), findsOneWidget);
      expect(byId('quantity.bulbs'), findsOneWidget);
      expectWordsApart(core.tester, within: list);
    });
  }

  for (final (url, request, empty, title) in [
    ('/things/lists', _expiring, sent.expiring([]), 'No dates coming up'),
    (_lowUrl, _low, sent.low([]), 'Nothing running low'),
  ]) {
    itemsTest('$url: loading, a refusal, "Try again", then its own empty words', (core) async {
      serve(core);
      final held = Held();
      core.server.handlers[request] = held.call;
      await openApp(core, url, me: member());
      expect(byId('loading.list'), findsOneWidget);
      held.answerAll(() => refusal(403, 'no'));
      await core.wait();
      expect(find.text('Server words.'), findsOneWidget);
      final before = core.server.count(request);
      await core.tester.tap(byId('button.list.retry'));
      await core.tester.tap(byId('button.list.retry'));
      await core.wait();
      expect(core.server.count(request), before + 1);
      held.answerAll(() => json(200, empty));
      await core.wait();
      expect(find.text(title), findsOneWidget);
    });

    itemsTest('$url says when only the first 200 are shown', (core) async {
      serve(core);
      core.server.handlers[request] = (_) => json(200, {...empty, 'more': true});
      await openApp(core, url, me: member());
      expect(find.text('Only the first 200 are shown.'), findsOneWidget);
    });

    itemsTest('$url follows the live events', (core) async {
      serve(core);
      await openApp(core, url, me: member());
      for (final event in ['items.changed', 'places.changed', 'household.changed']) {
        final before = core.server.count(request);
        core.socket.say(event);
        await core.wait();
        expect(core.server.count(request), greaterThan(before), reason: event);
      }
    });
  }

  itemsTest('a row that leaves running low is announced, and the focus goes to the next name', (core) async {
    serve(core);
    await openApp(core, _lowUrl, me: member());
    await tabTo(core, 'link.bulbs');
    heard(core);
    core.server.handlers[_low] = (_) => json(200, sent.low([_fuses]));
    core.socket.say('items.changed');
    await core.wait();
    expect(heard(core), ['Bulbs is no longer on the list.']);
    expect(isFocused(core, 'link.fuses'), isTrue);
  });

  itemsTest('what left while the list was closed is not announced on the way back', (core) async {
    serve(core);
    final router = await openApp(core, _lowUrl, me: member());
    router.go('/things/lists');
    await core.wait();
    core.server.handlers[_low] = (_) => json(200, sent.low([_fuses]));
    core.socket.say('items.changed');
    await core.wait();
    heard(core);
    router.go(_lowUrl);
    await core.wait();
    await core.wait();
    expect(byId('row.bulbs'), findsNothing);
    expect(byId('row.fuses'), findsOneWidget);
    expect(heard(core), isEmpty);
  });

  itemsTest('an open list of dates is read again when the household\'s day may have turned', zone: null, (core) async {
    serve(core);
    // This device does not know the household's time zone: only the server can tell.
    await openApp(core, '/things/lists', me: member());
    expect(within('eggs', 'Expires today, Mon 1 Mar'), findsOneWidget);
    core.server.handlers[_expiring] = (_) => json(200, sent.expiring([_milk, _eggs], today: '2027-03-02'));
    await core.wait(const Duration(minutes: 2));
    expect(within('eggs', 'Expired Mon 1 Mar'), findsOneWidget);
  });
}
