import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/device/time_zones.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/auth/press_start.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../../../core/device/device_zones.dart';
import '../../support.dart';

const _setUp = 'POST /api/v1/setup';

void main() {
  setUpAll(loadFonts);

  late final code = byId('field.code');
  late final name = byId('field.name');
  late final email = byId('field.email');
  late final password = byId('field.password');
  late final key = byId('button.setup');
  late final zoneKey = byId('button.zone');
  late final zones = byId('select.time-zone');
  late final languageKey = byId('button.language');
  late final note = byId('note.setup');

  late GoRouter router;

  Finder inputOf(Finder field) => find.descendant(of: field, matching: find.byType(TextField));

  String valueOf(WidgetTester tester, Finder field) => tester.widget<TextField>(inputOf(field)).controller!.text;

  Future<void> fill(
    Core core, {
    String code = 'the-setup-code',
    String name = 'Sam',
    String email = 'sam@example.test',
    String password = 'correct horse',
  }) async {
    await core.tester.enterText(find.byType(TextField).at(0), code);
    await core.tester.enterText(find.byType(TextField).at(1), name);
    await core.tester.enterText(find.byType(TextField).at(2), email);
    await core.tester.enterText(find.byType(TextField).at(3), password);
  }

  Future<void> press(Core core, Finder what) async {
    await core.tester.ensureVisible(what);
    await core.tester.tap(what);
    await core.wait();
  }

  List<Object?> bodies(Core core) => [
    for (final request in core.server.sent)
      if ('${request.method} ${request.path}' == _setUp) jsonDecode(request.data as String),
  ];

  void expectAtField(Core core, String field, Matcher reason) {
    final node = core.tester.getSemantics(byId(field));
    expect(node, isSemantics(isFocused: true));
    expect(node.getSemanticsData().validationResult, SemanticsValidationResult.invalid);
    expect(node.getSemanticsData().hint, reason);
  }

  void setupTest(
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
      core.server.handlers['GET /api/v1/setup'] = (_) => noContent();
      core.server.handlers[_setUp] = (_) => json(201, member());
      router = await openApp(core, '/setup');
      await body(core);
      await core.tester.pumpWidget(const SizedBox());
      await core.wait();
    },
    stored: {'homeganizr.language': language},
    overrides: [deviceTimeZonesProvider.overrideWithValue(DeviceZones(zone))],
  );

  const missing = 'What should we call you? Add your name to start.';
  const malformed = "That email doesn't look quite right. Check it and try again.";
  const short = 'That password is a bit short. Use at least 10 characters.';
  // The windows are high, so that every part is in view.
  for (final width in [320.0, 375.0, 800.0, 1280.0]) {
    for (final language in ['en', 'fr', 'es']) {
      setupTest(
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
    setupTest('the whole form fits the first screen at ${size.width}', size: size, (core) async {
      expect(core.tester.getBottomLeft(key).dy, lessThanOrEqualTo(size.height));
    });
  }

  setupTest('the right code signs the owner in and opens Now, and the first run is over', (core) async {
    expect(core.tester.getSemantics(byId('heading.page')), isSemantics(isFocused: true));
    await fill(core, code: ' the-setup-code ', name: '  Sam ', email: ' sam@example.test ');
    await press(core, key);
    expect(bodies(core), [
      {
        'code': 'the-setup-code',
        'name': 'Sam',
        'email': 'sam@example.test',
        'password': 'correct horse',
        'time_zone': 'Europe/Paris',
        'language': 'en',
      },
    ]);
    expect(core.state, isA<SignedIn>());
    expect(addressOf(router), '/now');
    router.go('/setup');
    await core.wait();
    expect(addressOf(router), '/now');
  });

  group('somebody else was faster', () {
    const words = 'This server is set up already. Sign in.';

    void isSetUp(Core core) {
      for (final request in [_setUp, 'GET /api/v1/setup']) {
        core.server.handlers[request] = (_) => refusal(404, 'not_found');
      }
    }

    setupTest('sign-in, which says so', (core) async {
      isSetUp(core);
      await fill(core);
      await press(core, key);
      await core.wait();
      expect(addressOf(router), '/signin');
      expect(find.text(words), findsOneWidget);
      final intro = core.tester.getRect(find.textContaining('Sign in with the email'));
      expect(core.tester.getTopLeft(find.byType(Note)).dy, greaterThan(intro.bottom + 8));
      expect(find.text('Server words.'), findsNothing);
    });

    setupTest('in another window of this browser: Now, for the member who is signed in', (core) async {
      isSetUp(core);
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      await fill(core);
      await press(core, key);
      await core.wait();
      expect(core.state, isA<SignedIn>());
      expect(addressOf(router), '/now');
    });

    setupTest('and the server does not say who is signed in: the form is gone, and the app can ask again', (
      core,
    ) async {
      isSetUp(core);
      core.server.handlers['GET /api/v1/me'] = (_) => refusal(503, 'unavailable');
      await fill(core);
      await press(core, key);
      await core.wait();
      expect(key, findsNothing);
      expect(core.state, isA<SessionUnknown>().having((s) => s.failed, 'failed', isTrue));
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      await core.done(core.session.refresh());
      await core.wait();
      expect(addressOf(router), '/now');
    });
  });

  setupTest('a pause after too many tries: the words of the server, and what was typed stays', (core) async {
    core.server.handlers[_setUp] = (_) => refusal(429, 'too_many_attempts');
    await fill(core);
    await press(core, key);
    expect(find.descendant(of: note, matching: find.text('Server words.')), findsOneWidget);
    expect(valueOf(core.tester, code), 'the-setup-code');
  });

  setupTest('one press, one request: two presses, and Enter then a press', (core) async {
    final held = Held();
    core.server.handlers[_setUp] = held.call;
    await fill(core);
    await core.tester.ensureVisible(key);
    // No frame between the two.
    await core.tester.tap(key);
    await core.tester.tap(key);
    await core.wait();
    expect(core.server.count(_setUp), 1);
    held.answer(refusal(429, 'too_many_attempts'));
    await core.wait();
    await core.tester.showKeyboard(inputOf(password));
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.tester.tap(key);
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(core.server.count(_setUp), 2);
    held.answer(json(201, member()));
    await core.wait();
    expect(addressOf(router), '/now');
  });

  setupTest('without a code nothing is sent', (core) async {
    await fill(core, code: '  ');
    await press(core, key);
    expectAtField(core, 'field.code', contains('Type the setup code first.'));
    expect(core.server.count(_setUp), 0);
  });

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
    setupTest('$what: nothing is sent, and the note is at the field', (core) async {
      await fill(core, name: typedName, email: typedEmail, password: typedPassword);
      await press(core, key);
      expect(find.descendant(of: byId('note.$field'), matching: find.text(said)), findsOneWidget);
      expectAtField(core, field, contains(said));
      expect(core.server.count(_setUp), 0);
    });
  }

  setupTest('every note that applies shows at its field at once, and goes when the field is changed', (core) async {
    await fill(core, code: '', name: 'n' * 81, email: 'sam', password: 'short');
    await press(core, key);
    final said = {
      'code': 'Type the setup code first. The server’s log or its settings have it.',
      'name': 'A name needs at least one visible character, up to 80.',
      'email': malformed,
      'password': short,
    };
    for (final MapEntry(key: field, value: words) in said.entries) {
      expect(find.descendant(of: byId('note.field.$field'), matching: find.text(words)), findsOneWidget);
    }
    expectAtField(core, 'field.code', contains(said['code']));
    expect(core.server.count(_setUp), 0);
    await core.tester.enterText(find.byType(TextField).at(1), 'Sam');
    await core.wait();
    expect(find.text(said['name']!), findsNothing);
    expect(find.text(said['email']!), findsOneWidget);
  });

  setupTest('a name of 80 characters and a password of 10 emoji are sent as they are', (core) async {
    await fill(core, name: 'n' * 80, password: '😀' * 10);
    await press(core, key);
    expect(bodies(core).single, containsPair('name', 'n' * 80));
    expect(bodies(core).single, containsPair('password', '😀' * 10));
  });

  for (final (code, field) in [
    ('wrong_setup_code', 'field.code'),
    ('invalid_name', 'field.name'),
    ('invalid_email', 'field.email'),
    ('password_too_short', 'field.password'),
  ]) {
    setupTest('$code: the words of the server at $field, until the form is sent again', (core) async {
      core.server.handlers[_setUp] = (_) => refusal(422, code);
      await fill(core);
      await press(core, key);
      expect(find.descendant(of: byId('note.$field'), matching: find.text('Server words.')), findsOneWidget);
      expectAtField(core, field, contains('Server words.'));
      final held = Held();
      core.server.handlers[_setUp] = held.call;
      await press(core, key);
      expect(find.text('Server words.'), findsNothing);
      held.answer(refusal(422, code));
      await core.wait();
    });
  }

  setupTest('a fault of the server: a plain line, and what was typed stays', (core) async {
    core.server.handlers[_setUp] = (_) => refusal(500, 'internal');
    await fill(core);
    await press(core, key);
    expect(find.text('The household can’t be set up right now. Try again in a moment.'), findsOneWidget);
    expect(
      [
        for (final field in [name, email, password]) valueOf(core.tester, field),
      ],
      ['Sam', 'sam@example.test', 'correct horse'],
    );
  });

  setupTest('"Change" opens the time zones with the focus in them, "Done" gives it back', (core) async {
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

  setupTest('a refused zone opens the picker, which also offers the name of the device', zone: 'Europe/Kiev', (
    core,
  ) async {
    core.server.handlers[_setUp] = (_) => refusal(422, 'invalid_time_zone');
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
    expect(core.server.count(_setUp), 1);
    await press(core, zones);
    await press(core, byId('select.time-zone.Europe/Kiev'));
    expect(core.tester.getSemantics(zones), isSemantics(value: 'Browser time zone (Europe/Kiev)'));
    expect(find.textContaining('Your days follow Kyiv', findRichText: true), findsOneWidget);
    core.server.handlers[_setUp] = (_) => json(201, member());
    await press(core, key);
    expect([for (final body in bodies(core)) (body! as Map)['time_zone']], ['Europe/Kyiv', 'Europe/Kiev']);
  });

  setupTest('a language choice changes the app at once, stays on the device and keeps what was typed', (core) async {
    core.server.handlers[_setUp] = (_) => refusal(429, 'too_many_attempts');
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
    await press(core, key);
    expect(bodies(core).last, containsPair('language', 'fr'));
  });

  setupTest('the fields say what they are to a password manager', (core) async {
    List<String> hints(Finder field) => core.tester.widget<TextField>(inputOf(field)).autofillHints!.toList();
    expect(core.tester.widget<TextField>(inputOf(code)).autofillHints, isNull);
    expect(hints(name), [AutofillHints.name]);
    expect(hints(email).first, AutofillHints.username);
    expect(hints(password), [AutofillHints.newPassword]);
  });

  setupTest('neither the code nor the password reaches a store', (core) async {
    await fill(core);
    await press(core, key);
    expect('${core.storage.values} ${core.state}', isNot(anyOf(contains('correct horse'), contains('the-setup-code'))));
  });
}
