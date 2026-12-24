import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/house/time_zones.dart';

import '../support.dart';
import 'frame_entries.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> press(Core core, String id) async {
    await core.tester.ensureVisible(byId(id));
    await core.tester.pump();
    await core.tester.tap(byId(id));
    await core.wait();
  }

  bool hasFocus(Core core, String id) =>
      core.tester.getSemantics(byId(id)).flagsCollection.isFocused == Tristate.isTrue;

  Finder line(String text) => find.textContaining(text, findRichText: true);

  screenTest('another member reads the time zone as a city and has no key', (core) async {
    await openApp(core, '/house', me: me(owner: false, timeZone: 'America/Argentina/Buenos_Aires'));
    expect(line('Time zone: Buenos Aires'), findsOneWidget);
    expect(byId('button.time-zone.change'), findsNothing);
  });

  screenTest('the picker takes the focus; Cancel and Escape give it back to Change', (core) async {
    await openApp(core, '/house', me: me());
    for (final close in [
      () => press(core, 'button.time-zone.cancel'),
      () async {
        await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await core.wait();
      },
      // The zone that the household has already asks nothing.
      () => press(core, 'button.time-zone.save'),
    ]) {
      await press(core, 'button.time-zone.change');
      expect(hasFocus(core, 'select.time-zone'), isTrue);
      expect(core.tester.getSemantics(byId('select.time-zone')).value, 'Europe/Paris');
      await close();
      expect(byId('select.time-zone'), findsNothing);
      expect(hasFocus(core, 'button.time-zone.change'), isTrue);
    }
    expect(core.server.requests.where((request) => request.startsWith('PATCH')), isEmpty);
  });

  screenTest('a time zone changed in another window shows here', (core) async {
    await openApp(core, '/house', me: me());
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, me(version: 2, timeZone: 'Asia/Tokyo'));
    core.socket.say('household.changed');
    await core.wait();
    expect(line('Time zone: Tokyo'), findsOneWidget);
  });

  test('the choices have today\'s names, UTC and the zone in use, each once', () {
    final zones = timeZoneChoices('Asia/Calcutta', names: () => ['Europe/Kiev', 'Europe/Kyiv', 'Asia/Tokyo']);
    expect(zones, ['Asia/Kolkata', 'Asia/Tokyo', 'Europe/Kyiv', 'UTC']);
    expect(timeZoneChoices('UTC', names: () => const []), contains('Europe/Paris'));
  });
}
