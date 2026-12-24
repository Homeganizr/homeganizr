import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';
import 'devices_entries.dart';

const _devices = 'GET /api/v1/devices';
const _ninety = "A device you don't use for 90 days leaves this list on its own.";

void main() {
  setUpAll(loadFonts);

  late final panel = byId('section.devices');
  late final signOutOthers = byId('button.devices.sign-out-others');
  Finder inRow(String id, String text) => find.descendant(of: byId('row.device.$id'), matching: find.text(text));

  /// The names of the rows, from the top.
  List<String> names(WidgetTester tester) => [
    for (final row in tester.widgetList<ArcadeRow>(find.descendant(of: panel, matching: find.byType(ArcadeRow))))
      row.name,
  ];

  for (final (name, size) in [('phone', const Size(375, 3000)), ('computer', const Size(1280, 3000))]) {
    screenTest('each row says which device, whether it is signed in and its last day, on the $name', size: size, (
      core,
    ) async {
      core.server.handlers[_devices] = (_) => json(200, [here, laptop, phoneOfSam]);
      await openApp(core, '/house', me: member());
      expect(names(core.tester), ['Chrome on Windows', 'Firefox on Mac', 'Safari on iOS']);
      for (final (id, lines) in [
        ('here', ['THIS DEVICE', 'SIGNED IN', 'Last used\u00a06\u00a0March\u00a02020']),
        ('laptop', ['SIGNED IN', 'Last used\u00a05\u00a0March\u00a02020']),
        ('phone', ['NOT SIGNED IN', 'Last used\u00a01\u00a0February\u00a02020']),
      ]) {
        for (final line in lines) {
          final shown = [
            for (final text in core.tester.widgetList<RichText>(
              find.descendant(of: byId('row.device.$id'), matching: find.byType(RichText)),
            ))
              text.text.toPlainText().replaceAll('\u00a0', ' '),
          ];
          expect(shown, contains(line.replaceAll('\u00a0', ' ')), reason: id);
        }
      }
      expect(find.descendant(of: panel, matching: find.text('THIS DEVICE')), findsOneWidget);
      expect(byId('button.device.here.remove'), findsNothing);
      final remove = core.tester.getSemantics(byId('button.device.laptop.remove')).getSemanticsData();
      expect(remove.label, 'Remove Firefox on Mac, last used 5 March 2020');
      expect(inRow('phone', 'Remove'), findsOneWidget);
      expect(find.text(_ninety), findsOneWidget);
      expect(signOutOthers, findsOneWidget);
      expectWordsApart(core.tester, within: panel);
    });
  }

  for (final (language, line) in [
    ('fr', 'Dernière utilisation : 5 mars 2020'),
    ('es', 'Último uso: 5 de marzo de 2020'),
  ]) {
    screenTest('the last day stays on one line in $language', size: const Size(320, 3600), (core) async {
      core.server.handlers[_devices] = (_) => json(200, [here, laptop, phoneOfSam]);
      await openApp(core, '/house', me: member(language: language));
      final shown = [
        for (final text in core.tester.widgetList<RichText>(
          find.descendant(of: byId('row.device.laptop'), matching: find.byType(RichText)),
        ))
          text.text.toPlainText(),
      ];
      final date = shown.singleWhere((text) => text.contains('2020'));
      expect(date.replaceAll('\u00a0', ' '), line);
      expect(date.substring(date.indexOf('5')), isNot(contains(' ')));
      expectWordsApart(core.tester, within: panel);
    });
  }

  for (final (language, expected) in [
    ('en', ['Homeganizr app on iOS', 'Homeganizr app on Android']),
    ('fr', ['Appli Homeganizr sur iOS', 'Appli Homeganizr sur Android']),
    ('es', ['App de Homeganizr en iOS', 'App de Homeganizr en Android']),
  ]) {
    screenTest('the app on a phone has its own name in $language', size: const Size(320, 3600), (core) async {
      core.server.handlers[_devices] = (_) =>
          json(200, [device('a', browser: 'app', system: 'ios'), device('b', browser: 'app', system: 'android')]);
      await openApp(core, '/house', me: member(language: language));
      expect(names(core.tester), expected);
      expectWordsApart(core.tester, within: panel);
    });
  }

  screenTest('what the server cannot tell is left out of the name', size: const Size(1280, 3000), (core) async {
    core.server.handlers[_devices] = (_) => json(200, [
      device('a', system: 'other'),
      device('b', browser: 'other', system: 'android'),
      device('c', browser: 'other', system: 'other'),
      // Words that this build does not know.
      device('d', browser: 'newer', system: 'newer'),
    ]);
    await openApp(core, '/house', me: member());
    expect(names(core.tester), ['Firefox', 'A browser on Android', 'A browser', 'A browser']);
  });

  screenTest(
    'while it loads and after a failure the key to sign out elsewhere is there, and "Try again" reads',
    size: const Size(1280, 3000),
    (core) async {
      final held = Held();
      core.server.handlers[_devices] = held.call;
      await openApp(core, '/house', me: member());
      expect(find.text('Loading your devices…'), findsOneWidget);
      expect(find.text(_ninety), findsNothing);
      expect(signOutOthers, findsOneWidget);
      held.answerAt(held.waiting - 1, refusal(403, 'forbidden'));
      await core.wait();
      expect(find.text('Your devices could not be loaded.'), findsOneWidget);
      expect(signOutOthers, findsOneWidget);

      final retry = byId('button.devices.retry');
      final asked = core.server.count(_devices);
      final again = Held();
      core.server.handlers[_devices] = again.call;
      core.tester
          .widget<ArcadeButton>(find.ancestor(of: retry, matching: find.byType(ArcadeButton)).first)
          .focusNode!
          .requestFocus();
      await core.tester.pump();
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.wait();
      expect(core.server.count(_devices), asked + 1);
      expect(find.text('Your devices could not be loaded.'), findsOneWidget);
      again.answer(json(200, [here, laptop]));
      await core.wait();
      expect(names(core.tester), ['Chrome on Windows', 'Firefox on Mac']);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'devices');
    },
  );

  screenTest('it follows other windows, and reads again when this one comes back', size: const Size(1280, 3000), (
    core,
  ) async {
    var devices = [here];
    core.server.handlers[_devices] = (_) => json(200, devices);
    await openApp(core, '/house', me: member());
    expect(names(core.tester), ['Chrome on Windows']);
    devices = [here, laptop];
    core.socket.say('devices.changed');
    await core.wait();
    expect(names(core.tester), ['Chrome on Windows', 'Firefox on Mac']);
    devices = [here, phoneOfSam];
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      core.tester.binding.handleAppLifecycleStateChanged(state);
    }
    await core.wait();
    expect(names(core.tester), ['Chrome on Windows', 'Safari on iOS']);
  });

  const tall = Size(1280, 3000);
  const others = 'POST /api/v1/devices/sign-out-others';
  String delete(String id) => 'DELETE /api/v1/devices/$id';
  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<void> press(Core core, String id) async {
    await core.tester.tap(byId('button.$id'));
    await core.wait();
  }

  /// Opens House with [devices], which the test can change.
  Future<void> open(Core core, List<Map<String, Object?>> devices) async {
    core.server.handlers[_devices] = (_) => json(200, devices);
    await openApp(core, '/house', me: member());
  }

  screenTest('two presses before the next frame open one dialog', size: tall, (core) async {
    await open(core, [here, laptop]);
    for (final (key, dialog) in [
      ('device.laptop.remove', 'remove-device'),
      ('devices.sign-out-others', 'sign-out-others'),
    ]) {
      await core.tester.tap(byId('button.$key'));
      await core.tester.tap(byId('button.$key'));
      await core.wait();
      expect(byId('dialog.$dialog'), findsOneWidget);
      await press(core, '$dialog.keep');
      expect(byId('dialog.$dialog'), findsNothing);
    }
  });

  group('"Remove"', () {
    screenTest('asks first with the name and the day, and "Keep it" sends nothing', size: tall, (core) async {
      final before = {...laptop, 'id': 'before', 'last_used_at': '2020-01-10T09:00:00Z'};
      await open(core, [here, laptop, before]);
      await press(core, 'device.before.remove');
      final dialog = byId('dialog.remove-device');
      final words = [
        for (final text in core.tester.widgetList<RichText>(
          find.descendant(of: dialog, matching: find.byType(RichText)),
        ))
          text.text.toPlainText().replaceAll('\u00a0', ' '),
      ].join('\n');
      expect(words, contains('Remove Firefox on Mac?'));
      expect(words, contains('Last used 10 January 2020.\nIt is signed out now and no longer remembered.'));
      final [first, second] = [
        for (final line in ['Last used', 'It is signed out now'])
          core.tester.getRect(
            find.descendant(of: dialog, matching: find.textContaining(line, findRichText: true)).last,
          ),
      ];
      expect(second.top - first.bottom, 10);
      await press(core, 'remove-device.keep');
      expect(dialog, findsNothing);
      expect(core.server.count(delete('before')), 0);
      expect(focused(), 'remove before');
    });

    screenTest('two presses send one request; the row leaves, it is said, and the next key has the focus', size: tall, (
      core,
    ) async {
      final devices = [here, laptop, phoneOfSam];
      final held = Held();
      core.server.handlers[delete('laptop')] = held.call;
      await open(core, devices);
      await press(core, 'device.laptop.remove');
      await core.tester.tap(byId('button.remove-device.confirm'));
      await core.tester.tap(byId('button.remove-device.confirm'));
      await core.wait();
      expect(core.server.count(delete('laptop')), 1);
      expect(byId('dialog.remove-device'), findsOneWidget);
      devices.removeAt(1);
      held.answer(noContent());
      await core.wait();
      expect(byId('dialog.remove-device'), findsNothing);
      expect(names(core.tester), ['Chrome on Windows', 'Safari on iOS']);
      expect(focused(), 'remove phone');
      expect(saidIn(core.tester), ['Firefox on Mac removed.']);
    });

    screenTest('the list comes later than the answer; after the last key the panel has the focus', size: tall, (
      core,
    ) async {
      await open(core, [here, laptop]);
      final list = Held();
      core.server.handlers[_devices] = list.call;
      // Somebody else was faster: that is done too.
      core.server.handlers[delete('laptop')] = (_) => refusal(404, 'device_not_found');
      await press(core, 'device.laptop.remove');
      await press(core, 'remove-device.confirm');
      expect(byId('dialog.remove-device'), findsNothing);
      expect(focused(), 'remove laptop');
      expect(find.text('Server words.'), findsNothing);
      list.answer(json(200, [here]));
      await core.wait();
      expect(names(core.tester), ['Chrome on Windows']);
      expect(focused(), 'devices');
    });

    screenTest('a refusal stands in the dialog, and the key works again', size: tall, (core) async {
      final devices = [here, laptop];
      core.server.handlers[delete('laptop')] = (_) => refusal(429, 'too_many_requests');
      await open(core, devices);
      await press(core, 'device.laptop.remove');
      await press(core, 'remove-device.confirm');
      expect(find.descendant(of: byId('dialog.remove-device'), matching: find.text('Server words.')), findsOneWidget);
      core.server.handlers[delete('laptop')] = (_) => refusal(503, 'unavailable');
      await press(core, 'remove-device.confirm');
      expect(find.descendant(of: byId('dialog.remove-device'), matching: find.text('Server words.')), findsOneWidget);
      core.server.handlers[delete('laptop')] = (_) => refusal(500, 'internal');
      await press(core, 'remove-device.confirm');
      expect(find.text('That did not work. Try again in a moment.'), findsOneWidget);
      core.server.handlers[delete('laptop')] = (_) => noContent();
      devices.removeLast();
      await press(core, 'remove-device.confirm');
      expect(byId('dialog.remove-device'), findsNothing);
      expect(core.server.count(delete('laptop')), 4);
    });

    screenTest(
      'the server says that it is this device: the dialog closes and the reason stands under the list',
      size: tall,
      (core) async {
        core.server.handlers[delete('laptop')] = (_) => refusal(409, 'current_device');
        await open(core, [here, laptop]);
        final reads = core.server.count(_devices);
        await press(core, 'device.laptop.remove');
        await press(core, 'remove-device.confirm');
        expect(byId('dialog.remove-device'), findsNothing);
        expect(find.descendant(of: byId('note.devices.answer'), matching: find.text('Server words.')), findsOneWidget);
        expect(core.server.count(_devices), reads + 1);
        expect(saidIn(core.tester), isEmpty);
        // It goes at the next action.
        await press(core, 'device.laptop.remove');
        expect(find.text('Server words.'), findsNothing);
      },
    );

    screenTest('a device removed in another window closes its dialog, and the next key has the focus', size: tall, (
      core,
    ) async {
      final devices = [here, laptop, phoneOfSam];
      await open(core, devices);
      await press(core, 'device.laptop.remove');
      devices.removeAt(1);
      core.socket.say('devices.changed');
      await core.wait();
      await core.wait();
      expect(byId('dialog.remove-device'), findsNothing);
      expect(focused(), 'remove phone');
      expect(core.server.count(delete('laptop')), 0);
    });

    screenTest('a row that leaves without the keyboard moves nothing', size: tall, (core) async {
      final devices = [here, laptop, phoneOfSam];
      await open(core, devices);
      await press(core, 'device.phone.remove');
      await press(core, 'remove-device.keep');
      devices.removeAt(1);
      core.socket.say('devices.changed');
      await core.wait();
      expect(names(core.tester), hasLength(2));
      expect(focused(), 'remove phone');
    });

    screenTest('an answer after the session has ended says nothing', size: tall, (core) async {
      final held = Held();
      core.server.handlers[delete('laptop')] = held.call;
      await open(core, [here, laptop]);
      await press(core, 'device.laptop.remove');
      await press(core, 'remove-device.confirm');
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      core.socket.say('session.ended');
      await core.wait();
      final reads = core.server.count(_devices);
      held.answer(refusal(409, 'current_device'));
      await core.wait();
      await core.wait();
      expect(core.tester.takeException(), isNull);
      expect(find.text('Server words.'), findsNothing);
      expect(byId('dialog.remove-device'), findsNothing);
      expect(core.server.count(_devices), reads);
    });
  });

  group('"Sign out everywhere else"', () {
    const result = 'Signed out everywhere else.';

    screenTest('two presses send one request; it is said, shown, and gone when another device joins', size: tall, (
      core,
    ) async {
      final devices = [here, laptop, phoneOfSam];
      final held = Held();
      core.server.handlers[others] = held.call;
      await open(core, devices);
      await press(core, 'devices.sign-out-others');
      await core.tester.tap(byId('button.sign-out-others.confirm'));
      await core.tester.tap(byId('button.sign-out-others.confirm'));
      await core.wait();
      expect(core.server.count(others), 1);
      // No way out while it is on its way.
      await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await core.wait();
      expect(byId('dialog.sign-out-others'), findsOneWidget);
      devices.removeRange(1, 3);
      held.answer(noContent());
      await core.wait();
      expect(byId('dialog.sign-out-others'), findsNothing);
      expect(names(core.tester), ['Chrome on Windows']);
      expect(find.text(result), findsOneWidget);
      expect(saidIn(core.tester), [result]);
      final key = core.tester.getSemantics(signOutOthers).getSemanticsData();
      expect(key.flagsCollection.isFocused.toBoolOrNull(), isTrue);

      devices.add(phoneOfSam);
      core.socket.say('devices.changed');
      await core.wait();
      expect(find.text(result), findsNothing);
    });

    screenTest('session.ended before the answer leaves this window signed in, at its dialog', size: tall, (core) async {
      final held = Held();
      core.server.handlers[others] = held.call;
      await open(core, [here, laptop]);
      await press(core, 'devices.sign-out-others');
      await press(core, 'sign-out-others.confirm');
      // The browser still sends the old cookie.
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      final asked = core.server.count('GET /api/v1/me');
      core.socket.say('session.ended');
      await core.wait(const Duration(seconds: 1));
      expect(core.server.count('GET /api/v1/me'), asked);
      expect(byId('dialog.sign-out-others'), findsOneWidget);
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      held.answer(noContent());
      await core.wait();
      await core.wait();
      expect(core.server.count('GET /api/v1/me'), asked + 1);
      expect(core.state, isA<SignedIn>());
      expect(find.text(result), findsOneWidget);
    });

    screenTest('"Keep them" sends nothing; a refusal and no answer in ten seconds stand in the dialog', size: tall, (
      core,
    ) async {
      await open(core, [here, laptop]);
      await press(core, 'devices.sign-out-others');
      await press(core, 'sign-out-others.keep');
      expect(core.server.count(others), 0);

      core.server.handlers[others] = (_) => refusal(429, 'too_many_requests');
      await press(core, 'devices.sign-out-others');
      await press(core, 'sign-out-others.confirm');
      final dialog = byId('dialog.sign-out-others');
      expect(find.descendant(of: dialog, matching: find.text('Server words.')), findsOneWidget);
      core.server.handlers[others] = Held().call;
      await press(core, 'sign-out-others.confirm');
      expect(find.text('Server words.'), findsNothing);
      await core.wait(const Duration(seconds: 10));
      expect(
        find.descendant(of: dialog, matching: find.text('That did not work. Try again in a moment.')),
        findsOneWidget,
      );
      expect(find.text(result), findsNothing);
      core.server.handlers[others] = (_) => noContent();
      await press(core, 'sign-out-others.confirm');
      expect(dialog, findsNothing);
      expect(find.text(result), findsOneWidget);
    });
  });
}
