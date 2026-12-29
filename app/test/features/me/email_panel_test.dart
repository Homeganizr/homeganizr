import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/design/design.dart';

import '../frame_entries.dart';
import '../password_field.dart';
import '../support.dart';
import 'form_steps.dart';

const _read = 'GET /api/v1/me/email-change';
const _ask = 'POST /api/v1/me/email-change';
const _cancel = 'DELETE /api/v1/me/email-change';
const _new = 'new@example.test';
const _password = 'the old password';

Map<String, Object?> _change([String email = _new]) => {'email': email, 'expires_at': '2030-12-05T12:00:00Z'};
Map<String, Object?> _waiting([String email = _new]) => {'waiting': _change(email)};
const Map<String, Object?> _none = {};

void main() {
  setUpAll(loadFonts);

  Future<void> open(Core core, {Map<String, Object?> state = _none}) async {
    core.server.handlers[_read] = (_) => json(200, state);
    await openApp(core, '/me', me: me());
    await core.wait();
  }

  Future<void> fill(Core core, {String email = ' $_new ', String password = _password}) async {
    await typeIn(core, 'email.new', email);
    await typeIn(core, 'email.password', password);
  }

  screenTest('two presses and Enter send one request; then it says where to look', (core) async {
    final held = Held();
    await open(core);
    expect(inPart('section.email', 'You sign in with sam@example.test.'), findsOneWidget);
    expect(byId('section.email-waiting'), findsNothing);
    core.server.handlers[_ask] = held.call;
    await fill(core);
    saidIn(core.tester);
    await press(core, 'button.email.send', times: 2);
    await enterIn(core, 'email.password');
    expect(core.server.count(_ask), 1);
    expect(isBusy(core, 'email.send'), isTrue);
    expect(lastBody(core, 'POST'), {'password': _password, 'email': _new});
    core.server.handlers[_read] = (_) => json(200, _waiting());
    held.answer(json(202, _change()));
    await core.wait();
    expect(inPart('section.email-waiting', 'Waiting for confirmation at $_new.'), findsOneWidget);
    // Nothing has changed yet.
    expect(inPart('section.email', 'You sign in with sam@example.test.'), findsOneWidget);
    expect(typedIn(core, 'email.new'), isEmpty);
    expect(typedIn(core, 'email.password'), isEmpty);
    await core.wait(const Duration(milliseconds: 100));
    expect(saidIn(core.tester).single, startsWith('Waiting for confirmation at $_new. Check the mailbox'));
  });

  screenTest('a new request takes the place of the one that waits', (core) async {
    await open(core, state: _waiting('first@example.test'));
    core.server.handlers[_ask] = (_) {
      core.server.handlers[_read] = (_) => json(200, _waiting());
      return json(202, _change());
    };
    await fill(core);
    await press(core, 'button.email.send');
    expect(inPart('section.email-waiting', _new), findsOneWidget);
    expect(find.textContaining('first@example.test'), findsNothing);
  });

  screenTest('an address or a password that is missing is not sent', (core) async {
    await open(core);
    await fill(core, email: '  ');
    await press(core, 'button.email.send');
    expect(isFocused(core.tester, 'field.email.new'), isTrue);
    await fill(core, password: '');
    await press(core, 'button.email.send');
    expect(isFocused(core.tester, 'field.email.password'), isTrue);
    expect(core.server.count(_ask), 0);
  });

  for (final (status, code, field) in [
    (422, 'invalid_email', 'new'),
    (422, 'email_unchanged', 'new'),
    (422, 'wrong_password', 'password'),
    (429, 'too_many_attempts', 'password'),
  ]) {
    screenTest('$code stands at its field; the password is emptied only when it is the reason', (core) async {
      await open(core);
      core.server.handlers[_ask] = (_) => refusal(status, code);
      await fill(core);
      await press(core, 'button.email.send');
      expect(byId('note.field.email.$field'), findsOneWidget);
      expect(isFocused(core.tester, 'field.email.$field'), isTrue);
      expect(typedIn(core, 'email.new').trim(), _new);
      expect(typedIn(core, 'email.password'), field == 'password' ? isEmpty : _password);
    });
  }

  screenTest('too many requests: the words of the server under the form', (core) async {
    await open(core);
    core.server.handlers[_ask] = (_) => refusal(429, 'too_many_requests');
    await fill(core);
    await press(core, 'button.email.send');
    expect(inPart('note.email', 'Server words.'), findsOneWidget);
  });

  screenTest('"Cancel the change" pressed twice sends one request, and the focus goes to the form', (core) async {
    final held = Held();
    await open(core, state: _waiting());
    core.server.handlers[_cancel] = held.call;
    await press(core, 'button.email.cancel', times: 2);
    expect(core.server.count(_cancel), 1);
    core.server.handlers[_read] = (_) => json(200, _none);
    held.answer(noContent());
    await core.wait();
    expect(byId('section.email-waiting'), findsNothing);
    expect(isFocused(core.tester, 'field.email.new'), isTrue);
  });

  screenTest('a cancel that is refused says so where the change waits', (core) async {
    await open(core, state: _waiting());
    core.server.handlers[_cancel] = (_) => refusal(503, 'unavailable');
    await press(core, 'button.email.cancel');
    final refused = find.descendant(of: byId('note.email-waiting'), matching: find.byType(ArcadeText));
    expect(refused, findsOneWidget);
    expect(byId('section.email-waiting'), findsOneWidget);
    // Another window asks for another address: the note was not about that one.
    core.server.handlers[_read] = (_) => json(200, _waiting('other@example.test'));
    core.socket.say('email_change.changed');
    await core.wait();
    expect(inPart('section.email-waiting', 'other@example.test'), findsOneWidget);
    expect(refused, findsNothing);
  });

  screenTest('it follows the live event, and the confirmed address shows at once', (core) async {
    await open(core);
    core.server.handlers[_read] = (_) => json(200, _waiting());
    core.socket.say('email_change.changed');
    await core.wait();
    expect(byId('section.email-waiting'), findsOneWidget);

    core.server.handlers[_read] = (_) => json(200, _none);
    final after = me(version: 2);
    (after['member']! as Map<String, Object?>)['email'] = _new;
    core.socket
      ..say('me.updated', {'me': after})
      ..say('email_change.changed');
    await core.wait();
    expect(byId('section.email-waiting'), findsNothing);
    expect(inPart('section.email', 'You sign in with $_new.'), findsOneWidget);
  });

  screenTest('a failed read says so and can be tried again; the form works meanwhile', (core) async {
    core.server.handlers[_read] = (_) => refusal(403, 'forbidden');
    await openApp(core, '/me', me: me());
    await core.wait();
    expect(find.text('We could not check whether a change of email is waiting.'), findsOneWidget);
    expect(byId('field.email.new'), findsOneWidget);
    core.server.handlers[_read] = (_) => json(200, _waiting());
    await press(core, 'button.email-change.retry');
    expect(byId('section.email-waiting'), findsOneWidget);
  });

  screenTest('after a refused password the next one can be typed at once', (core) async {
    await open(core);
    core.server.handlers[_ask] = (_) => refusal(422, 'wrong_password');
    await fill(core);
    await enterIn(core, 'email.password');
    expect(await typedOnIn(core, 'email.password', 'the next one'), 'the next one');
  });

  screenTest('leaving the screen does not offer the password to the browser', (core) async {
    await open(core);
    await fill(core);
    core.tester.testTextInput.log.clear();
    core.container.read(routerProvider).go('/things');
    await core.wait(const Duration(seconds: 1));
    final ends = core.tester.testTextInput.log.where((call) => call.method == 'TextInput.finishAutofillContext');
    expect(ends.map((MethodCall call) => call.arguments), everyElement(isFalse));
    expect(ends, isNotEmpty);
  });
}
