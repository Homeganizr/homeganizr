import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/time_zones.dart';

import '../../core/device/device_zones.dart';
import '../frame_entries.dart';
import '../support.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> press(Core core, String id) async {
    await core.tester.ensureVisible(byId(id));
    await core.tester.pump();
    await core.tester.tap(byId(id));
    await core.wait();
  }

  bool hasFocus(Core core, String id) => isFocused(core.tester, id);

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

  const patch = 'PATCH /api/v1/household';
  // A short list, so that each choice is on the screen.
  final zones = [deviceTimeZonesProvider.overrideWithValue(const DeviceZones('Europe/Paris'))];
  Future<void> chooseTokyo(Core core) async {
    await press(core, 'button.time-zone.change');
    await press(core, 'select.time-zone');
    await press(core, 'select.time-zone.Asia/Tokyo');
    await press(core, 'button.time-zone.save');
  }

  screenTest('a new zone asks once; two presses send one request; then it is announced and Change has the focus', (
    core,
  ) async {
    final held = Held();
    core.server.handlers[patch] = held.call;
    await openApp(core, '/house', me: me());
    await chooseTokyo(core);
    expect(find.text('Change the time zone to Tokyo?'), findsOneWidget);
    expect(hasFocus(core, 'button.time-zone.keep'), isTrue);
    expect(core.server.count(patch), 0);

    await core.tester.tap(byId('button.time-zone.confirm'));
    await core.tester.tap(byId('button.time-zone.confirm'), warnIfMissed: false);
    await core.wait();
    expect(core.server.count(patch), 1);
    expect(bodyOf(core.server.sent.last), {'time_zone': 'Asia/Tokyo'});

    core.server.handlers['GET /api/v1/me'] = (_) => json(200, me(version: 2, timeZone: 'Asia/Tokyo'));
    held.answer(json(200, {'id': 'home', 'time_zone': 'Asia/Tokyo'}));
    await core.wait();
    expect(byId('dialog.time-zone'), findsNothing);
    expect(byId('select.time-zone'), findsNothing);
    expect(line('Time zone: Tokyo'), findsOneWidget);
    expect(hasFocus(core, 'button.time-zone.change'), isTrue);
    await core.wait(const Duration(milliseconds: 100));
    expect(saidIn(core.tester), ['Time zone changed to Tokyo.']);
  }, overrides: zones);

  screenTest('the new city shows at once, before the member is read again', (core) async {
    core.server.handlers[patch] = (_) => json(200, {'id': 'home', 'time_zone': 'Asia/Tokyo'});
    await openApp(core, '/house', me: me());
    await chooseTokyo(core);
    final read = Held();
    core.server.handlers['GET /api/v1/me'] = read.call;
    await press(core, 'button.time-zone.confirm');
    expect(read.waiting, 1);
    expect(line('Time zone: Tokyo'), findsOneWidget);
    expect(line('Time zone: Paris'), findsNothing);
    read.answer(json(200, me(version: 2, timeZone: 'Asia/Tokyo')));
    await core.wait();
    expect(line('Time zone: Tokyo'), findsOneWidget);
  }, overrides: zones);

  screenTest('Keep sends nothing and the picker shows the zone in use again, also in its list', (core) async {
    await openApp(core, '/house', me: me());
    await chooseTokyo(core);
    await press(core, 'button.time-zone.keep');
    expect(core.tester.getSemantics(byId('select.time-zone')).value, 'Europe/Paris');
    await press(core, 'select.time-zone');
    expect(core.tester.getSemantics(byId('select.time-zone.Europe/Paris')), isSemantics(isChecked: true));
    expect(core.tester.getSemantics(byId('select.time-zone.Asia/Tokyo')), isSemantics(isChecked: false));
    expect(core.server.count(patch), 0);
  }, overrides: zones);

  for (final (name, answer, words) in [
    ('a refusal', () => refusal(422, 'invalid_time_zone'), 'Server words.'),
    ('a server error', () => refusal(500, 'internal'), 'That could not be saved. Try again in a moment.'),
  ]) {
    screenTest('$name closes the dialog and stands in the panel; the picker keeps the choice', (core) async {
      core.server.handlers[patch] = (_) => answer();
      await openApp(core, '/house', me: me());
      await chooseTokyo(core);
      await press(core, 'button.time-zone.confirm');
      expect(byId('dialog.time-zone'), findsNothing);
      expect(find.descendant(of: byId('note.time-zone'), matching: find.text(words)), findsOneWidget);
      expect(core.tester.getSemantics(byId('select.time-zone')).value, 'Asia/Tokyo');
      expect(line('Time zone: Paris'), findsOneWidget);
    }, overrides: zones);
  }

  screenTest('a time zone changed in another window shows here', (core) async {
    await openApp(core, '/house', me: me());
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, me(version: 2, timeZone: 'Asia/Tokyo'));
    core.socket.say('household.changed');
    await core.wait();
    expect(line('Time zone: Tokyo'), findsOneWidget);
  });
}
