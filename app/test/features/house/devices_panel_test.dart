import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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
    screenTest('the last day stays on one line in $language', size: const Size(320, 3000), (core) async {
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
}
