import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/device/server_clock.dart';
import 'package:homeganizr/core/household/household_clock.dart';
import 'package:homeganizr/core/household/members.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/household/today.dart';

import '../support.dart';

/// A zone that is [before] ahead of UTC until [change], and [after] from then on.
HouseholdClock _zone(double before, [String? change, double? after]) => HouseholdClock('Test/Zone', (_, at) {
  final hours = change != null && !at.isBefore(DateTime.parse(change)) ? after! : before;
  return Duration(minutes: (hours * 60).round());
});

void main() {
  group("the household's next day", () {
    String? next(HouseholdClock clock, String now) => clock.nextDayAfter(DateTime.parse(now))?.toIso8601String();

    test('starts at its midnight, not the one of the device', () {
      expect(next(_zone(1), '2026-12-02T22:59:00Z'), '2026-12-02T23:00:00.000Z');
      expect(next(_zone(1), '2026-12-02T23:00:00Z'), '2026-12-03T23:00:00.000Z');
      expect(next(_zone(-5), '2026-12-03T04:00:00Z'), '2026-12-03T05:00:00.000Z');
      expect(next(_zone(5.75), '2026-12-31T18:00:00Z'), '2026-12-31T18:15:00.000Z');
    });

    test('is 23 or 25 hours away when the clocks change that day', () {
      // Paris, 29 March 2026 at 01:00 UTC, and 25 October 2026 at 01:00 UTC.
      expect(next(_zone(1, '2026-03-29T01:00:00Z', 2), '2026-03-28T23:30:00Z'), '2026-03-29T22:00:00.000Z');
      expect(next(_zone(2, '2026-10-25T01:00:00Z', 1), '2026-10-24T22:30:00Z'), '2026-10-25T23:00:00.000Z');
    });

    test('starts at the change when the clocks jump over midnight', () {
      // Santiago, 6 September 2026: at 24:00 it is 01:00.
      expect(next(_zone(-4, '2026-09-06T04:00:00Z', -3), '2026-09-06T03:00:00Z'), '2026-09-06T04:00:00.000Z');
    });

    test('starts at the first midnight when the clocks go back over it', () {
      // Havana, 1 November 2026: at 01:00 it is 00:00 again.
      expect(next(_zone(-4, '2026-11-01T05:00:00Z', -5), '2026-11-01T03:00:00Z'), '2026-11-01T04:00:00.000Z');
    });

    test('and its day now', () {
      expect(_zone(1).dayAt(DateTime.parse('2026-12-02T22:59:59Z')), '2026-12-02');
      expect(_zone(1).dayAt(DateTime.parse('2026-12-02T23:00:00Z')), '2026-12-03');
      expect(_zone(-12).dayAt(DateTime.parse('2027-01-01T11:59:00Z')), '2026-12-31');
    });

    test('are unknown for a zone that the device does not know', () {
      final clock = HouseholdClock('Mars/Base', (_, _) => null);
      expect(clock.dayAt(DateTime.now()), isNull);
      expect(clock.nextDayAfter(DateTime.now()), isNull);
    });
  });

  group('the moment of a time in the household', () {
    String? at(HouseholdClock clock, String day, String time) => clock.momentOf(day, time)?.toUtc().toIso8601String();

    test('does not depend on the zone of the device', () {
      expect(at(_zone(1), '2026-12-02', '20:00'), '2026-12-02T19:00:00.000Z');
      expect(at(_zone(-5), '2026-12-02', '20:00'), '2026-12-03T01:00:00.000Z');
      expect(at(HouseholdClock('Mars/Base', (_, _) => null), '2026-12-02', '20:00'), isNull);
    });

    test('follows a clock change: a time that is skipped is the change, one that comes twice is the first', () {
      final spring = _zone(1, '2026-03-29T01:00:00Z', 2);
      expect(at(spring, '2026-03-29', '01:30'), '2026-03-29T00:30:00.000Z');
      expect(at(spring, '2026-03-29', '02:30'), '2026-03-29T01:00:00.000Z');
      expect(at(spring, '2026-03-29', '03:00'), '2026-03-29T01:00:00.000Z');
      final autumn = _zone(2, '2026-10-25T01:00:00Z', 1);
      expect(at(autumn, '2026-10-25', '02:30'), '2026-10-25T00:30:00.000Z');
      expect(at(autumn, '2026-10-25', '03:00'), '2026-10-25T02:00:00.000Z');
    });
  });

  coreTest("the server's clock goes on from its last answer, whatever the device says", (core) async {
    final clock = core.container.read(serverClockProvider);
    expect(clock.now(), core.time.now().toUtc());
    clock.hear('Wed, 02 Dec 2026 22:59:00 GMT');
    await core.wait(const Duration(seconds: 90));
    expect(clock.now(), DateTime.utc(2026, 12, 2, 23, 0, 30));
    for (final broken in [null, '', 'tomorrow', 'Wed, 02 Foo 2026 22:59:00 GMT']) {
      clock.hear(broken);
    }
    expect(clock.now(), DateTime.utc(2026, 12, 2, 23, 0, 30));
  });

  coreTest("today is null without a member, and follows the household's time zone", (core) async {
    await core.open(me: member());
    final day = core.show(householdDayProvider);
    core.container.read(serverClockProvider).hear('Wed, 02 Dec 2026 23:30:00 GMT');
    await core.wait();
    expect(day.read(), '2026-12-03');
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    await core.done(core.session.signOut());
    await core.wait();
    expect(day.read(), isNull);
  }, overrides: [zoneOffsetOverride(const Duration(hours: 1))]);

  group('the places', () {
    Place place(String id, [String? parent]) => Place(id: id, name: id, parentId: parent);
    final tree = PlaceTree([
      place('home'),
      place('kitchen', 'home'),
      place('cupboard', 'kitchen'),
      place('shelf', 'cupboard'),
      place('garage', 'home'),
    ]);
    List<String> ids(List<Place> places) => [for (final place in places) place.id];

    test('are a tree under Home', () {
      expect(tree.home!.id, 'home');
      expect(ids(tree.rooms), ['kitchen', 'garage']);
      expect(ids(tree.childrenOf('kitchen')), ['cupboard']);
      expect(tree.childrenOf('shelf'), isEmpty);
      expect(ids(tree.pathTo('shelf')), ['home', 'kitchen', 'cupboard', 'shelf']);
      expect(tree.pathTo('gone'), isEmpty);
    });

    test('are in one room each, but for Home', () {
      expect(tree.roomOf('shelf')!.id, 'kitchen');
      expect(tree.roomOf('garage')!.id, 'garage');
      expect(tree.roomOf('home'), isNull);
      expect(tree.roomOf('gone'), isNull);
    });

    test('say how deep they go', () {
      expect(tree.heightOf('home'), 4);
      expect(tree.heightOf('kitchen'), 3);
      expect(tree.heightOf('garage'), 1);
    });

    test('have names that are compared as the server does', () {
      expect(cleanPlaceName('  e\u0301cole  '), '\u00e9cole');
      expect(cleanPlaceName('E\u0301tage\u0300re'), '\u00c9tag\u00e8re');
      expect(sameName('\u00c9cole ', 'e\u0301COLE'), isTrue);
      expect(sameName('Ecole', '\u00e9cole'), isFalse);
      expect(pathText(tree.pathTo('cupboard').map((it) => it.name)), 'home › kitchen › cupboard');
    });

    test('of a broken list never loop', () {
      expect(PlaceTree([place('a', 'b'), place('b', 'a')]).pathTo('a'), hasLength(2));
      expect(PlaceTree([place('a', 'b'), place('b', 'a')]).heightOf('a'), 2);
      expect(PlaceTree([]).rooms, isEmpty);
    });
  });

  coreTest('the shared lists each follow their own event', (core) async {
    core.server.handlers['GET /api/v1/places'] = (_) => json(200, [
      {'id': 'home', 'name': 'Home'},
    ]);
    core.server.handlers['GET /api/v1/members'] = (_) => json(200, [
      {'id': 'sam', 'name': 'Sam', 'colour': 'cyan', 'owner': true},
    ]);
    await core.open(me: member());
    core.socket.hello();
    await core.wait();
    final places = core.show(householdPlacesProvider);
    final members = core.show(householdMembersProvider);
    await core.wait();
    expect(places.read().data!.home!.name, 'Home');
    expect(members.read().data!.single.name, 'Sam');
    core.socket.say('members.changed');
    await core.wait();
    core.socket
      ..say('places.changed')
      ..say('tasks.changed');
    await core.wait();
    expect(core.server.count('GET /api/v1/places'), 2);
    expect(core.server.count('GET /api/v1/members'), 2);
  });
}
