import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart' show SignedIn;

import '../frame_entries.dart';
import '../password_field.dart';
import '../support.dart';
import 'form_steps.dart';

const _change = 'PUT /api/v1/me/password';
const _old = 'the old password';
const _next = 'a brand new one';

void main() {
  setUpAll(loadFonts);

  Future<void> fill(Core core, {String current = _old, String next = _next}) async {
    await typeIn(core, 'password.current', current);
    await typeIn(core, 'password.next', next);
  }

  screenTest('two presses and Enter send one request; then both fields are empty and it says so', (core) async {
    final held = Held();
    core.server.handlers[_change] = held.call;
    await openApp(core, '/me', me: me());
    await fill(core);
    saidIn(core.tester);
    await press(core, 'button.password.save', times: 2);
    await enterIn(core, 'password.next');
    expect(core.server.count(_change), 1);
    expect(isBusy(core, 'password.save'), isTrue);
    expect(lastBody(core, 'PUT'), {'password': _old, 'new_password': _next});
    held.answer(noContent());
    await core.wait();
    expect(typedIn(core, 'password.current'), isEmpty);
    expect(typedIn(core, 'password.next'), isEmpty);
    const said = 'Your password is changed. Every other device is signed out.';
    expect(inPart('section.password', said), findsOneWidget);
    await core.wait(const Duration(milliseconds: 100));
    expect(saidIn(core.tester), contains(said));
    expect(await undoneIn(core, 'password.next'), isEmpty);
    expect(core.storage.values.toString(), isNot(contains(_next)));
  });

  screenTest('the end of the old session does not sign this window out', (core) async {
    final held = Held();
    core.server.handlers[_change] = held.call;
    await openApp(core, '/me', me: me());
    await fill(core);
    await press(core, 'button.password.save');
    core.socket.say('session.ended');
    await core.wait();
    expect(core.state, isA<SignedIn>());
    held.answer(noContent());
    await core.wait();
    expect(core.state, isA<SignedIn>());
    expect(byId('section.password'), findsOneWidget);
    core.socket.hello();
    await core.wait();
  });

  for (final (what, current, next, field, words) in [
    ('no current password', '', _next, 'current', null),
    ('no new password', _old, '', 'next', null),
    ('a short new password', _old, 'too short', 'next', 'Use at least 10 characters'),
    ('a long new password', _old, 'a' * 257, 'next', 'Use at most 256 characters'),
  ]) {
    screenTest('$what is not sent, and its field has the focus', (core) async {
      await openApp(core, '/me', me: me());
      await fill(core, current: current, next: next);
      await press(core, 'button.password.save');
      expect(core.server.count(_change), 0);
      expect(isFocused(core.tester, 'field.password.$field'), isTrue);
      expect(byId('note.field.password.$field'), findsOneWidget);
      if (words != null) expect(inPart('section.password', words), findsWidgets);
    });
  }

  for (final (status, code, words) in [
    (422, 'wrong_password', "That password isn't right. Check it and try again."),
    (429, 'too_many_attempts', 'Server words.'),
  ]) {
    screenTest('$code empties the current password alone, and says so there', (core) async {
      core.server.handlers[_change] = (_) => refusal(status, code);
      await openApp(core, '/me', me: me());
      await fill(core);
      await press(core, 'button.password.save');
      expect(inPart('note.field.password.current', words), findsOneWidget);
      expect(typedIn(core, 'password.current'), isEmpty);
      expect(typedIn(core, 'password.next'), _next);
      expect(isFocused(core.tester, 'field.password.current'), isTrue);
      expect(await typedOnIn(core, 'password.current', 'again'), 'again');
    });
  }

  screenTest('without an answer both stay typed, and the note stands under the form', (core) async {
    await openApp(core, '/me', me: me());
    await fill(core);
    await press(core, 'button.password.save');
    expect(byId('note.password'), findsOneWidget);
    expect(typedIn(core, 'password.current'), _old);
    expect(typedIn(core, 'password.next'), _next);
  });

  screenTest('a late answer does not close the field of another form that is being typed in', (core) async {
    final held = Held();
    core.server.handlers[_change] = held.call;
    await openApp(core, '/me', me: me());
    await fill(core);
    await press(core, 'button.password.save');
    await typeIn(core, 'profile.name', 'Sa');
    core.tester.testTextInput.log.clear();
    held.answer(noContent());
    await core.wait();
    expect(
      core.tester.testTextInput.log.map((call) => call.method),
      isNot(contains('TextInput.finishAutofillContext')),
    );
    expect(await typedOnIn(core, 'profile.name', 'Sammy'), 'Sammy');
  });
}
