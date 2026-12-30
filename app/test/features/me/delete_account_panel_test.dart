import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart' show SignedIn, SignedOut;

import '../frame_entries.dart';
import '../house/members_entries.dart' show listed, noor, sam;
import '../password_field.dart';
import '../support.dart';
import 'form_steps.dart';

const _delete = 'POST /api/v1/me/deletion';
const _members = 'GET /api/v1/members';
const _word = 'correct horse';
const _said = 'Your account is deleted. An email confirms it.';

void main() {
  setUpAll(loadFonts);

  Future<void> openAsMember(Core core) => openApp(core, '/me', me: me(owner: false));

  screenTest('the panel warns, and two presses and Enter send one request; then the sign-in screen says it', (
    core,
  ) async {
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await openAsMember(core);
    expect(inPart('section.delete-account', 'This deletes your account for good.'), findsOneWidget);
    expect(await isLearnedFrom(core, 'delete-account.password'), isFalse);
    await typeIn(core, 'delete-account.password', _word);
    await press(core, 'button.delete-account', times: 2);
    await enterIn(core, 'delete-account.password');
    expect(core.server.count(_delete), 1);
    expect(isBusy(core, 'delete-account'), isTrue);
    expect(lastBody(core, 'POST'), {'password': _word});
    held.answer(noContent());
    await core.wait();
    await core.wait(const Duration(seconds: 1));
    expect(core.state, isA<SignedOut>());
    expect(find.text(_said), findsOneWidget);
    expect(core.storage.values.toString(), isNot(contains(_word)));
  });

  screenTest('the end of the session that comes before the answer waits for it', (core) async {
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await openAsMember(core);
    await typeIn(core, 'delete-account.password', _word);
    await press(core, 'button.delete-account');
    core.socket.say('session.ended');
    await core.wait();
    expect(core.state, isA<SignedIn>());
    held.answer(noContent());
    await core.wait();
    await core.wait(const Duration(seconds: 1));
    expect(core.state, isA<SignedOut>());
    expect(find.text(_said), findsOneWidget);
  });

  screenTest('a question of the page that is refused first does not hide why the session ended', (core) async {
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await openAsMember(core);
    await typeIn(core, 'delete-account.password', _word);
    await press(core, 'button.delete-account');
    core.server.handlers['GET /api/v1/devices'] = (_) => refusal(401, 'not_signed_in');
    core.socket.say('devices.changed');
    await core.wait();
    expect(core.state, isA<SignedIn>());
    held.answer(noContent());
    await core.wait();
    await core.wait(const Duration(seconds: 1));
    expect(find.text(_said), findsOneWidget);
  });

  screenTest('a session that ended for another reason does not say that the account is deleted', (core) async {
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await openAsMember(core);
    await typeIn(core, 'delete-account.password', _word);
    await press(core, 'button.delete-account');
    core.socket.say('session.ended');
    core.server.handlers['GET /api/v1/me'] = (_) => refusal(401, 'not_signed_in');
    held.answer(refusal(401, 'not_signed_in'));
    await core.wait();
    await core.wait(const Duration(seconds: 1));
    expect(core.state, isA<SignedOut>());
    expect(find.text(_said), findsNothing);
  });

  screenTest('an empty password is not sent', (core) async {
    await openAsMember(core);
    await press(core, 'button.delete-account');
    expect(core.server.count(_delete), 0);
    expect(isFocused(core.tester, 'field.delete-account.password'), isTrue);
    expect(byId('note.field.delete-account.password'), findsOneWidget);
  });

  for (final (status, code, words) in [
    (422, 'wrong_password', "That password isn't right. Check it and try again."),
    (429, 'too_many_attempts', 'Server words.'),
  ]) {
    screenTest('$code empties the password and says so there, still signed in', (core) async {
      core.server.handlers[_delete] = (_) => refusal(status, code);
      await openAsMember(core);
      await typeIn(core, 'delete-account.password', _word);
      await press(core, 'button.delete-account');
      expect(inPart('note.field.delete-account.password', words), findsOneWidget);
      expect(typedIn(core, 'delete-account.password'), isEmpty);
      expect(core.state, isA<SignedIn>());
      // A later end of the session has nothing to do with it.
      core.server.handlers['GET /api/v1/me'] = (_) => refusal(401, 'not_signed_in');
      core.socket.say('session.ended');
      await core.wait();
      expect(core.state, isA<SignedOut>());
      expect(find.text(_said), findsNothing);
    });
  }

  for (final (what, answer, words) in [
    ('a refusal', () => refusal(409, 'owner_must_hand_over'), 'Server words.'),
    ('a busy server', () => refusal(503, 'unavailable'), 'Server words.'),
    ('a fault', () => refusal(500, 'internal'), 'Your account could not be deleted. Try again in a moment.'),
  ]) {
    screenTest('$what stands under the form, and the password stays', (core) async {
      core.server.handlers[_delete] = (_) => answer();
      await openAsMember(core);
      await typeIn(core, 'delete-account.password', _word);
      await press(core, 'button.delete-account');
      expect(inPart('note.delete-account', words), findsOneWidget);
      expect(typedIn(core, 'delete-account.password'), _word);
    });
  }

  for (final size in [phone, computer]) {
    screenTest('the owner of others is sent to House at ${size.width}px, and the last member reads why not', (
      core,
    ) async {
      var list = [sam, noor];
      core.server.handlers[_members] = (_) => json(200, list);
      final router = await openApp(core, '/me', me: me());
      expect(inPart('section.delete-account', 'make another member the owner on House'), findsOneWidget);
      expect(byId('field.delete-account.password'), findsNothing);
      expect(byId('button.delete-account'), findsNothing);

      list = [sam];
      core.socket.say('members.changed');
      await core.wait();
      expect(inPart('section.delete-account', 'You are the only member of this household'), findsOneWidget);
      expect(byId('link.delete-account.house'), findsNothing);

      list = [sam, noor];
      core.socket.say('members.changed');
      await core.wait();
      await core.tester.ensureVisible(byId('link.delete-account.house'));
      await core.wait(const Duration(seconds: 1));
      await core.tester.tap(byId('link.delete-account.house'));
      await core.wait();
      expect(addressOf(router), '/house');
    }, size: size);
  }

  screenTest('after a handover elsewhere, the form comes by itself', (core) async {
    core.server.handlers[_members] = (_) => json(200, [listed('sam', 'Sam'), listed('noor', 'Noor', owner: true)]);
    await openApp(core, '/me', me: me());
    expect(byId('field.delete-account.password'), findsNothing);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, me(version: 2, owner: false));
    core.socket.say('me.updated', {'me': me(version: 2, owner: false)});
    await core.wait();
    expect(byId('field.delete-account.password'), findsOneWidget);
  });
}
