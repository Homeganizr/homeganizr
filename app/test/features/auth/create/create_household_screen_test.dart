import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/time_zones.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/auth/press_start.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../../../core/device/device_zones.dart';
import '../../support.dart';

const _create = 'POST /api/v1/household-confirmations';
const _creation = 'GET /api/v1/household-creation';

void main() {
  setUpAll(loadFonts);

  late final name = byId('field.name');
  late final email = byId('field.email');
  late final password = byId('field.password');
  late final key = byId('button.create');
  late final zoneKey = byId('button.zone');
  late final zones = byId('select.time-zone');
  late final languageKey = byId('button.language');
  late final note = byId('note.create');

  Finder inputOf(Finder field) => find.descendant(of: field, matching: find.byType(TextField));

  String valueOf(WidgetTester tester, Finder field) => tester.widget<TextField>(inputOf(field)).controller!.text;

  Future<void> fill(
    Core core, {
    String name = 'Sam',
    String email = 'sam@example.test',
    String password = 'correct horse',
  }) async {
    await core.tester.enterText(find.byType(TextField).at(0), name);
    await core.tester.enterText(find.byType(TextField).at(1), email);
    await core.tester.enterText(find.byType(TextField).at(2), password);
  }

  Future<void> press(Core core, Finder what) async {
    await core.tester.ensureVisible(what);
    await core.tester.tap(what);
    await core.wait();
  }

  List<Object?> bodies(Core core) => [
    for (final request in core.server.sent)
      if ('${request.method} ${request.path}' == _create) jsonDecode(request.data as String),
  ];

  void expectAtField(Core core, String field, Matcher reason) {
    final node = core.tester.getSemantics(byId(field));
    expect(node, isSemantics(isFocused: true));
    expect(node.getSemanticsData().validationResult, SemanticsValidationResult.invalid);
    expect(node.getSemanticsData().hint, reason);
  }

  void createTest(
    String what,
    Future<void> Function(Core core) body, {
    String zone = 'Europe/Paris',
    Size size = phone,
    String language = 'en',
  }) => coreTest(
    what,
    (core) async {
      core.tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(core.tester.view.reset);
      core.server.handlers[_creation] = (_) => json(200, {'open': true});
      core.server.handlers[_create] = (_) => json(202, null);
      await openApp(core, '/create');
      await body(core);
      await core.tester.pumpWidget(const SizedBox());
      await core.wait();
    },
    stored: {'homeganizr.language': language},
    overrides: [deviceTimeZonesProvider.overrideWithValue(DeviceZones(zone))],
  );

  // The windows are high, so that every part is in view.
  for (final width in [320.0, 375.0, 800.0, 1280.0]) {
    for (final language in ['en', 'fr', 'es']) {
      createTest(
        'the words stand apart at $width in $language, with a note and both choices open',
        size: Size(width, 1600),
        language: language,
        (core) async {
          // All but the last line: the helper takes the place of a link in a sentence for a word of its own.
          final parts = find.byWidgetPredicate(
            (widget) => switch (widget) {
              Heading() || Note() || ArcadeTextInput() || TimeZoneRow() => true,
              TimeZonePicker() || LanguageKeys() || PressStart() || ArcadeButton() => true,
              _ => false,
            },
          );
          await press(core, key);
          await press(core, zoneKey);
          await press(core, languageKey);
          expectWordsApart(core.tester, within: parts);
        },
      );
    }
  }

  for (final size in [phone, computer]) {
    createTest('the whole form fits the first screen at ${size.width}', size: size, (core) async {
      expect(core.tester.getBottomLeft(key).dy, lessThanOrEqualTo(size.height));
    });
  }

  for (final address in ['new@example.test', 'taken@example.test']) {
    createTest('"Check your inbox" for $address, and nothing more', (core) async {
      await fill(core, name: '  Sam ', email: ' $address ');
      await press(core, key);
      expect(find.text('Check your inbox'), findsOneWidget);
      expect(find.text('Open the email for the next step.'), findsOneWidget);
      expect(find.textContaining(address), findsNothing);
      expect(bodies(core), [
        {'name': 'Sam', 'email': address, 'password': 'correct horse', 'time_zone': 'Europe/Paris'},
      ]);
    });
  }

  createTest('"Send a new link" opens the form with an empty password', (core) async {
    await fill(core);
    await press(core, key);
    await press(core, byId('button.new-link'));
    expect(find.text('Set up your household'), findsOneWidget);
    expect(valueOf(core.tester, password), isEmpty);
    await fill(core, password: '');
    await press(core, key);
    expect(core.server.count(_create), 1);
    await fill(core, password: 'another correct horse');
    await press(core, key);
    expect(find.text('Check your inbox'), findsOneWidget);
    expect(core.server.count(_create), 2);
  });

  createTest('one press, one request: two presses, and Enter then a press', (core) async {
    final held = Held();
    core.server.handlers[_create] = held.call;
    await fill(core);
    await core.tester.ensureVisible(key);
    // No frame between the two.
    await core.tester.tap(key);
    await core.tester.tap(key);
    await core.wait();
    expect(core.server.count(_create), 1);
    held.answer(refusal(429, 'too_many_requests'));
    await core.wait();
    await core.tester.showKeyboard(inputOf(password));
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.tester.tap(key);
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(core.server.count(_create), 2);
    held.answer(json(202, null));
    await core.wait();
    expect(find.text('Check your inbox'), findsOneWidget);
  });

  const missing = 'What should we call you? Add your name to start.';
  const malformed = "That email doesn't look quite right. Check it and try again.";
  const short = 'That password is a bit short. Use at least 10 characters.';
  for (final (what, typedName, typedEmail, typedPassword, said, field) in [
    ('an empty name', '  ', 'sam@example.test', 'correct horse', missing, 'field.name'),
    ('a name that nobody sees', '\u200B\u2060', 'sam@example.test', 'correct horse', missing, 'field.name'),
    ('an email without "@"', 'Sam', 'sam.example.test', 'correct horse', malformed, 'field.email'),
    ('a password of 9 characters', 'Sam', 'sam@example.test', '123456789', short, 'field.password'),
    ('a password of 9 emoji', 'Sam', 'sam@example.test', '😀' * 9, short, 'field.password'),
    (
      'a password of 257 characters',
      'Sam',
      'sam@example.test',
      'x' * 257,
      'That password is too long. Use at most 256 characters.',
      'field.password',
    ),
  ]) {
    createTest('$what: nothing is sent, and the note is at the field', (core) async {
      await fill(core, name: typedName, email: typedEmail, password: typedPassword);
      await press(core, key);
      expect(find.descendant(of: note, matching: find.text(said)), findsOneWidget);
      expect(core.tester.getSemantics(note).getSemanticsData().role, SemanticsRole.alert);
      expectAtField(core, field, contains(said));
      expect(core.server.count(_create), 0);
    });
  }

  createTest('a name of 80 characters and a password of 10 emoji are sent as they are', (core) async {
    await fill(core, name: 'n' * 80, password: '😀' * 10);
    await press(core, key);
    expect(bodies(core).single, containsPair('name', 'n' * 80));
    expect(bodies(core).single, containsPair('password', '😀' * 10));
  });

  for (final (code, field) in [
    ('invalid_name', 'field.name'),
    ('invalid_email', 'field.email'),
    ('password_too_short', 'field.password'),
  ]) {
    createTest('$code: the words of the server at $field, until the form is sent again', (core) async {
      core.server.handlers[_create] = (_) => refusal(422, code);
      await fill(core, name: 'n' * 81);
      await press(core, key);
      expect(bodies(core).single, containsPair('name', 'n' * 81));
      expect(find.descendant(of: note, matching: find.text('Server words.')), findsOneWidget);
      expectAtField(core, field, contains('Server words.'));
      final held = Held();
      core.server.handlers[_create] = held.call;
      await press(core, key);
      expect(find.text('Server words.'), findsNothing);
      held.answer(refusal(422, code));
      await core.wait();
    });
  }

  createTest('a fault of the server: a plain line, and what was typed stays', (core) async {
    core.server.handlers[_create] = (_) => refusal(500, 'internal');
    await fill(core);
    await press(core, key);
    expect(find.text('Creating a household is not available right now. Try again in a moment.'), findsOneWidget);
    expect(
      [
        for (final field in [name, email, password]) valueOf(core.tester, field),
      ],
      ['Sam', 'sam@example.test', 'correct horse'],
    );
  });

  createTest('"Change" opens the time zones with the focus in them, "Done" gives it back', (core) async {
    expect(find.textContaining('Paris', findRichText: true), findsOneWidget);
    expect(zones, findsNothing);
    await press(core, zoneKey);
    expect(core.tester.getSemantics(zones), isSemantics(isFocused: true, value: 'Europe/Paris'));
    await press(core, zones);
    await press(core, byId('select.time-zone.Asia/Tokyo'));
    expect(find.textContaining('Your days follow Tokyo', findRichText: true), findsOneWidget);
    await press(core, zoneKey);
    expect(zones, findsNothing);
    expect(core.tester.getSemantics(zoneKey), isSemantics(isFocused: true, label: 'Change time zone'));
    await fill(core);
    await press(core, key);
    expect(bodies(core).single, containsPair('time_zone', 'Asia/Tokyo'));
  });

  createTest('a refused zone opens the picker, which also offers the name of the device', zone: 'Europe/Kiev', (
    core,
  ) async {
    core.server.handlers[_create] = (_) => refusal(422, 'invalid_time_zone');
    await fill(core);
    await press(core, key);
    expect(find.text('Server words.'), findsOneWidget);
    expect(
      core.tester.getSemantics(zones),
      isSemantics(
        isFocused: true,
        value: 'Europe/Kyiv',
        hint: 'Server words.',
        validationResult: SemanticsValidationResult.invalid,
      ),
    );
    expect(core.server.count(_create), 1);
    await press(core, zones);
    await press(core, byId('select.time-zone.Europe/Kiev'));
    expect(core.tester.getSemantics(zones), isSemantics(value: 'Browser time zone (Europe/Kiev)'));
    expect(find.textContaining('Your days follow Kyiv', findRichText: true), findsOneWidget);
    core.server.handlers[_create] = (_) => json(202, null);
    await press(core, key);
    expect([for (final body in bodies(core)) (body! as Map)['time_zone']], ['Europe/Kyiv', 'Europe/Kiev']);
  });

  createTest('a language choice changes the app at once, stays on the device and keeps what was typed', (core) async {
    core.server.handlers[_create] = (_) => refusal(429, 'too_many_requests');
    await fill(core);
    await press(core, key);
    await press(core, languageKey);
    expect(core.tester.getSemantics(byId('choice.language.en')), isSemantics(isFocused: true, isChecked: true));
    await press(core, byId('choice.language.fr'));
    expect(find.textContaining('Tes journées suivent Paris', findRichText: true), findsOneWidget);
    expect(core.storage.values['homeganizr.language'], 'fr');
    expect(find.text('Server words.'), findsNothing);
    expect(valueOf(core.tester, password), 'correct horse');
    await press(core, languageKey);
    expect(core.tester.getSemantics(languageKey), isSemantics(isFocused: true));
  });

  screenTest('creation is closed: sign-in', (core) async {
    core.server.handlers[_creation] = (_) => json(200, {'open': false});
    final router = await openApp(core, '/create');
    await core.wait();
    expect(addressOf(router), '/signin');
  });

  createTest('creation closes while the form is open: sign-in', (core) async {
    core.server.handlers[_creation] = (_) => json(200, {'open': false});
    core.server.handlers[_create] = (_) => refusal(403, 'household_creation_closed');
    await fill(core);
    await press(core, key);
    await core.wait();
    expect(byId('button.signin'), findsOneWidget);
  });

  createTest('the fields say what they are to a password manager', (core) async {
    List<String> hints(Finder field) => core.tester.widget<TextField>(inputOf(field)).autofillHints!.toList();
    expect(hints(name), [AutofillHints.name]);
    expect(hints(email).first, AutofillHints.username);
    expect(hints(password), [AutofillHints.newPassword]);
  });

  createTest('the password reaches no store', (core) async {
    await fill(core);
    await press(core, key);
    expect('${core.storage.values} ${core.state}', isNot(contains('correct horse')));
  });
}
