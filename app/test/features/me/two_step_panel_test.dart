import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../demo.dart';
import '../frame_entries.dart';
import '../password_field.dart';
import '../support.dart';
import '../two_step_entries.dart';
import 'form_steps.dart';

const _state = 'GET /api/v1/me/two-step';
const _confirm = 'POST /api/v1/me/two-step';
const _start = 'POST /api/v1/me/two-step/setup';
const _turnOff = 'POST /api/v1/me/two-step/removal';
const _newCodes = 'POST /api/v1/me/two-step/recovery-codes';
const _password = 'the old password';
const _phone = MethodChannel('homeganizr/secret');
const _panel = 'section.two-step';

void main() {
  setUpAll(loadFonts);

  /// What the phone was asked to do: `(method, what)`.
  late List<(String, Object?)> asked;
  late bool opens;

  /// Holds the phone's answer back until it completes.
  Completer<void>? opening;

  /// Opens Me. [left] is the number of recovery codes, null while two-step sign-in is off.
  Future<void> open(Core core, {int? left, Map<String, Object?>? as}) async {
    asked = [];
    opens = true;
    opening = null;
    final messenger = core.tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_phone, (call) async {
      asked.add((call.method, call.arguments));
      if (call.method != 'open') return null;
      await opening?.future;
      return opens;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_phone, null));
    core.server.handlers[_state] = (_) => json(200, twoStep(left: left));
    await openApp(core, '/me', me: as ?? me());
    await core.wait();
  }

  Future<void> toKey(Core core) async {
    core.server.handlers[_start] = (_) => json(200, twoStepSetup());
    await typeIn(core, 'two-step.password', _password);
    await press(core, 'button.two-step.on');
    await core.wait(const Duration(milliseconds: 100));
  }

  Future<void> toCodes(Core core) async {
    await toKey(core);
    core.server.handlers[_confirm] = (_) {
      core.server.handlers[_state] = (_) => json(200, twoStep(left: 10));
      return json(200, recoveryCodes());
    };
    await typeIn(core, 'two-step.code', '123456');
    await press(core, 'button.two-step.confirm');
    await core.wait(const Duration(milliseconds: 100));
  }

  /// Everything that the page says.
  String page(Core core) => [
    for (final text in core.tester.widgetList<RichText>(find.byType(RichText))) text.text.toPlainText(),
    for (final field in core.tester.widgetList<EditableText>(find.byType(EditableText))) field.controller.text,
  ].join(' ');

  screenTest('it stands after Password', (core) async {
    await open(core);
    final password = core.tester.getTopLeft(byId('section.password')).dy;
    final here = core.tester.getTopLeft(byId(_panel)).dy;
    expect(password < here && here < core.tester.getTopLeft(byId('section.language')).dy, isTrue);
    expect(inPart(_panel, 'an authenticator app'), findsOneWidget);
  });

  for (final size in [phone, computer]) {
    screenTest('at ${size.width}px it is turned on: the key, a code, the recovery codes once', (core) async {
      await open(core);
      final started = Held();
      core.server.handlers[_start] = started.call;
      await typeIn(core, 'two-step.password', _password);
      await press(core, 'button.two-step.on', times: 2);
      await enterIn(core, 'two-step.password');
      expect(core.server.count(_start), 1);
      expect(lastBody(core, 'POST'), {'password': _password});
      started.answer(json(200, twoStepSetup()));
      await core.wait(const Duration(milliseconds: 100));

      expect(core.tester.getSemantics(byId('image.two-step')), isSemantics(isImage: true));
      expect(core.tester.getSemantics(byId('image.two-step')).label, contains('QR code'));
      final qr = core.tester.getSize(find.byType(QrCodeView));
      expect((qr.width, qr.height), (240, 240));
      expect(typedIn(core, 'two-step.key'), 'JBSW Y3DP EHPK 3PXP JBSW Y3DP EHPK 3PXP');
      expect(byId('field.two-step.password'), findsNothing);
      await core.tester.ensureVisible(byId(_panel));
      await core.wait();
      expectWordsApart(core.tester, within: byId(_panel));

      final confirmed = Held();
      core.server.handlers[_confirm] = confirmed.call;
      await typeIn(core, 'two-step.code', '123 456');
      await press(core, 'button.two-step.confirm', times: 2);
      await enterIn(core, 'two-step.code');
      expect(core.server.count(_confirm), 1);
      expect(lastBody(core, 'POST'), {'code': '123 456'});
      // The other message comes first: the key stays until the answer.
      core.server.handlers[_state] = (_) => json(200, twoStep(left: 10));
      core.socket.say('me.updated', {'me': me(version: 2)});
      await core.wait();
      expect(byId('image.two-step'), findsOneWidget);
      saidIn(core.tester);
      confirmed.answer(json(200, recoveryCodes()));
      await core.wait(const Duration(milliseconds: 100));

      expect(byId('image.two-step'), findsNothing);
      for (final code in theCodes) {
        expect(inPart('section.two-step-codes', code), findsOneWidget);
      }
      expect(inPart(_panel, 'they are not shown again'), findsOneWidget);
      expect(saidIn(core.tester), contains('Two-step sign-in is on.'));
      await core.tester.ensureVisible(byId(_panel));
      await core.wait();
      expectWordsApart(core.tester, within: byId(_panel));
      // They stay while the state is read again behind them.
      core.socket.say('me.updated', {'me': me(version: 3)});
      await core.wait();
      expect(inPart(_panel, theCodes.last), findsOneWidget);

      await press(core, 'button.two-step.codes.done');
      expect(page(core), isNot(contains(theCodes.first)));
      expect(inPart(_panel, 'Two-step sign-in is on.'), findsOneWidget);
      expect(inPart(_panel, '10 recovery codes left.'), findsOneWidget);
      expect(core.storage.values.toString(), isNot(contains(theCodes.first)));
      expect(core.storage.values.toString(), isNot(contains(theKey)));
    }, size: size);
  }

  screenTest('Copy takes the key without its spaces', (core) async {
    await open(core);
    await toKey(core);
    await press(core, 'button.two-step.copy');
    expect(asked.last, ('copy', theKey));
    expect(inPart('note.two-step.copy', 'Copied'), findsOneWidget);
  });

  screenTest('Copy of the recovery codes gives one on each line', (core) async {
    await open(core);
    await toCodes(core);
    await press(core, 'button.two-step.codes.copy');
    expect(asked.last, ('copy', theCodes.join('\n')));
  });

  screenTest('a phone opens the key in an app, once for two presses, and says when it has none', (core) async {
    await open(core);
    await toKey(core);
    final answer = opening = Completer<void>();
    await press(core, 'button.two-step.open', times: 2);
    answer.complete();
    await core.wait();
    expect(asked.where((one) => one.$1 == 'open'), [('open', theUri)]);
    expect(inPart('note.two-step.open', 'No app'), findsNothing);
    opens = false;
    await press(core, 'button.two-step.open');
    expect(inPart('note.two-step.open', 'No app on this device could open it.'), findsOneWidget);
  });

  screenTest('Android is told while the key or the codes can be read', (core) async {
    await open(core);
    await toKey(core);
    expect(asked, [('shows', true)]);
    await press(core, 'button.two-step.cancel');
    expect(asked, [('shows', true), ('shows', false)]);
    await toCodes(core);
    asked.clear();
    await press(core, 'button.two-step.codes.done');
    expect(asked, [('shows', false)]);
  });

  for (final size in [phone, computer]) {
    screenTest('at ${size.width}px each step comes into view from its start', (core) async {
      Rect at(String id) => core.tester.getRect(byId(id));
      void startsInView(String id) => expect(at(id).top, inInclusiveRange(0, size.height / 2), reason: id);

      await open(core);
      await toKey(core);
      startsInView(_panel);
      await press(core, 'button.two-step.cancel');
      startsInView(_panel);
      await toCodes(core);
      startsInView(_panel);
      expect(at('text.two-step.code.1').bottom, lessThan(size.height));
      await press(core, 'button.two-step.codes.done');
      await core.wait();
      startsInView(_panel);
    }, size: size);
  }

  screenTest('Cancel forgets the key, and nothing is on', (core) async {
    await open(core);
    await toKey(core);
    await press(core, 'button.two-step.cancel');
    expect(page(core), isNot(contains('JBSW')));
    expect(byId('field.two-step.password'), findsOneWidget);
    expect(typedIn(core, 'two-step.password'), isEmpty);
    expect(core.server.count(_confirm), 0);
  });

  screenTest('leaving the screen ends the recovery codes', (core) async {
    await open(core);
    await toCodes(core);
    await press(core, 'link.me.house');
    await press(core, 'link.me');
    await core.wait();
    expect(byId(_panel), findsOneWidget);
    expect(page(core), isNot(contains(theCodes.first)));
  });

  screenTest('a wrong password is refused at its field, and undo does not bring it back', (core) async {
    core.server.handlers[_start] = (_) => refusal(422, 'wrong_password');
    await open(core);
    await typePassword(core, 'two-step.password', _password);
    await press(core, 'button.two-step.on');
    expect(inPart('note.field.two-step.password', "That password isn't right."), findsOneWidget);
    expect(isFocused(core.tester, 'field.two-step.password'), isTrue);
    expect(await undoneIn(core, 'two-step.password'), isEmpty);
  });

  for (final (status, code) in [(422, 'wrong_code'), (429, 'too_many_attempts'), (429, 'too_many_codes')]) {
    screenTest('$code keeps the key on the screen, and empties the code', (core) async {
      core.server.handlers[_confirm] = (_) => refusal(status, code);
      await open(core);
      await toKey(core);
      await typeIn(core, 'two-step.code', '123456');
      await press(core, 'button.two-step.confirm');
      expect(byId('image.two-step'), findsOneWidget);
      expect(inPart('note.field.two-step.code', 'Server words.'), findsOneWidget);
      expect(typedIn(core, 'two-step.code'), isEmpty);
      expect(isFocused(core.tester, 'field.two-step.code'), isTrue);
      expect(await typedOnIn(core, 'two-step.code', '654321'), '654321');
    });
  }

  screenTest('a key that is too old goes, with the words of the server', (core) async {
    core.server.handlers[_confirm] = (_) => refusal(409, 'two_step_setup_over');
    await open(core);
    await toKey(core);
    await typeIn(core, 'two-step.code', '123456');
    await press(core, 'button.two-step.confirm');
    expect(page(core), isNot(contains('JBSW')));
    expect(inPart('note.two-step', 'Server words.'), findsOneWidget);
    expect(byId('button.two-step.on'), findsOneWidget);
  });

  screenTest('it was turned on elsewhere: the refusal reads the state again', (core) async {
    await open(core);
    core.server.handlers[_state] = (_) => json(200, twoStep(left: 1));
    core.server.handlers[_start] = (_) => refusal(409, 'two_step_on');
    await typeIn(core, 'two-step.password', _password);
    await press(core, 'button.two-step.on');
    await core.wait();
    expect(inPart(_panel, 'Two-step sign-in is on.'), findsOneWidget);
    expect(inPart(_panel, '1 recovery code left.'), findsOneWidget);
    expect(inPart('note.two-step', 'Server words.'), findsOneWidget);
  });

  screenTest('new recovery codes: the password and a code, one request, then the codes once', (core) async {
    await open(core, left: 3);
    final held = Held();
    core.server.handlers[_newCodes] = held.call;
    await press(core, 'button.two-step.new-codes', times: 2);
    expect(isFocused(core.tester, 'field.two-step.password'), isTrue);
    // A recovery code does not do here.
    expect(byId('button.two-step.kind'), findsNothing);
    await typeIn(core, 'two-step.password', _password);
    await typeIn(core, 'two-step.code', '123456');
    await press(core, 'button.two-step.new-codes.confirm', times: 2);
    await enterIn(core, 'two-step.code');
    expect(core.server.count(_newCodes), 1);
    expect(lastBody(core, 'POST'), {'password': _password, 'code': '123456'});
    held.answer(json(200, recoveryCodes()));
    core.server.handlers[_state] = (_) => json(200, twoStep(left: 10));
    await core.wait();
    expect(inPart(_panel, theCodes.first), findsOneWidget);
    await press(core, 'button.two-step.codes.done');
    expect(inPart(_panel, '10 recovery codes left.'), findsOneWidget);
  });

  screenTest('it is turned off with a recovery code, one request', (core) async {
    await open(core, left: 3);
    final held = Held();
    core.server.handlers[_turnOff] = held.call;
    await press(core, 'button.two-step.turn-off');
    await typeIn(core, 'two-step.password', _password);
    await press(core, 'button.two-step.kind');
    expect(isFocused(core.tester, 'field.two-step.code'), isTrue);
    expect(typedIn(core, 'two-step.password'), _password);
    await typeIn(core, 'two-step.code', theCodes.first);
    await press(core, 'button.two-step.turn-off.confirm', times: 2);
    await enterIn(core, 'two-step.code');
    expect(core.server.count(_turnOff), 1);
    expect(lastBody(core, 'POST'), {'password': _password, 'code': theCodes.first});
    core.server.handlers[_state] = (_) => json(200, twoStep());
    saidIn(core.tester);
    held.answer(noContent());
    await core.wait(const Duration(milliseconds: 100));
    expect(byId('button.two-step.on'), findsOneWidget);
    expect(typedIn(core, 'two-step.password'), isEmpty);
    expect(saidIn(core.tester), contains('Two-step sign-in is off.'));
  });

  for (final (status, code) in [(422, 'wrong_code'), (429, 'too_many_codes')]) {
    screenTest('$code keeps the password, and a missing one is not sent', (core) async {
      core.server.handlers[_turnOff] = (_) => refusal(status, code);
      await open(core, left: 3);
      await press(core, 'button.two-step.turn-off');
      await press(core, 'button.two-step.turn-off.confirm');
      expect(inPart('note.field.two-step.password', 'Type your password'), findsOneWidget);
      await typeIn(core, 'two-step.password', _password);
      await press(core, 'button.two-step.turn-off.confirm');
      expect(inPart('note.field.two-step.code', 'Type the 6 digits'), findsOneWidget);
      expect(core.server.count(_turnOff), 0);
      await typeIn(core, 'two-step.code', '123456');
      await press(core, 'button.two-step.turn-off.confirm');
      expect(inPart('note.field.two-step.code', 'Server words.'), findsOneWidget);
      expect(typedIn(core, 'two-step.password'), _password);
      expect(typedIn(core, 'two-step.code'), isEmpty);
    });
  }

  screenTest('a change in another window shows by itself, and closes what was open', (core) async {
    await open(core, left: 3);
    await press(core, 'button.two-step.turn-off');
    core.server.handlers[_state] = (_) => json(200, twoStep());
    core.socket.say('me.updated', {'me': me(version: 2)});
    await core.wait();
    await core.wait();
    expect(byId('button.two-step.on'), findsOneWidget);
    expect(byId('field.two-step.code'), findsNothing);
  });

  screenTest('without the state there is a way to try again', (core) async {
    await openApp(core, '/me', me: me());
    // It asks twice more by itself.
    await core.wait(const Duration(seconds: 5));
    expect(byId('button.two-step.on'), findsNothing);
    core.server.handlers[_state] = (_) => json(200, twoStep());
    await press(core, 'button.two-step.state.retry');
    await core.wait();
    expect(byId('button.two-step.on'), findsOneWidget);
  });

  screenTest('a public demo has a note in its place', (core) async {
    onDemo(core, 'public');
    await open(core);
    expect(byId('note.demo.two-step'), findsOneWidget);
    expect(byId('button.two-step.on'), findsNothing);
  });

  screenTest('a refusal of the demo that the app did not know of speaks for itself', (core) async {
    core.server.handlers[_start] = (_) => refusal(403, 'not_in_public_demo');
    await open(core);
    await typeIn(core, 'two-step.password', _password);
    await press(core, 'button.two-step.on');
    expect(inPart('note.two-step', 'Server words.'), findsOneWidget);
  });

  for (final language in ['en', 'fr', 'es']) {
    for (final scale in [1.0, 3.12]) {
      screenTest('every step fits a phone in $language, $scale times as large', (core) async {
        core.tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(core, as: me(language: language));
        void fits() => expectWordsApart(core.tester, within: byId(_panel));
        fits();
        await toKey(core);
        fits();
        await press(core, 'button.two-step.cancel');
        await toCodes(core);
        fits();
        await press(core, 'button.two-step.codes.done');
        fits();
        await press(core, 'button.two-step.turn-off');
        await press(core, 'button.two-step.kind');
        fits();
      }, size: const Size(375, 16000));
    }
  }
}
