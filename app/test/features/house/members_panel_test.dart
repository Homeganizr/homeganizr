import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/design/design.dart';

import '../password_field.dart';
import '../support.dart';
import 'members_entries.dart';

final _panel = byId('section.members');
Finder _inPanel(String text) => find.descendant(of: _panel, matching: find.text(text));
Finder _keyOf(String id) => byId('button.$id');

const _failedLine = 'The email could not be sent. You can try again.';

class _Lists {
  List<Object> members = [sam, noor];
  List<Object> invites = [];
}

Future<_Lists> _open(
  Core core, {
  List<Object>? members,
  List<Object>? invites,
  Map<String, Object?>? me,
  Map<String, Handler> more = const {},
}) async {
  final lists = _Lists()
    ..members = members ?? [sam, noor]
    ..invites = invites ?? [];
  core.server.handlers.addAll({
    'GET /api/v1/members': (_) => json(200, lists.members),
    'GET /api/v1/invites': (_) => json(200, lists.invites),
    ...more,
  });
  await openApp(core, '/house', me: me ?? member());
  await core.wait();
  return lists;
}

/// The rows, from top to bottom.
List<String> _rows(WidgetTester tester) {
  final rows = <(double, String)>[];
  for (final id in ['sam', 'noor', 'lee']) {
    for (final row in byId('row.member.$id').evaluate()) {
      rows.add((tester.getTopLeft(find.byElementPredicate((e) => e == row)).dy, id));
    }
  }
  for (final id in ['kim', 'robin']) {
    for (final row in byId('row.invite.$id').evaluate()) {
      rows.add((tester.getTopLeft(find.byElementPredicate((e) => e == row)).dy, id));
    }
  }
  rows.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, id) in rows) id];
}

/// Whether the keyboard is on the control [id].
bool _hasFocus(String id) {
  final focused = FocusManager.instance.primaryFocus?.context;
  return find.descendant(of: byId(id), matching: find.byElementPredicate((e) => e == focused)).evaluate().isNotEmpty;
}

/// Puts the keyboard on the control, as Tab does.
Future<void> _focus(Core core, String id) async {
  Focus.of(core.tester.element(find.descendant(of: byId(id), matching: find.byType(MouseRegion)).first)).requestFocus();
  await core.wait();
  expect(_hasFocus(id), isTrue, reason: '$id takes the focus');
}

Finder _editor(String id) => find.descendant(of: byId('field.$id'), matching: find.byType(EditableText));
String _typed(WidgetTester tester, String id) => tester.widget<EditableText>(_editor(id)).controller.text;
bool _isBusy(WidgetTester tester, String id) =>
    tester.widget<ArcadeButton>(find.byWidgetPredicate((w) => w is ArcadeButton && w.id == id)).busy;

/// Presses the key [id] twice before the next frame.
Future<void> _pressTwice(Core core, String id) async {
  // The page first ends its scroll to a field that was typed in.
  await core.wait(const Duration(milliseconds: 300));
  await core.tester.ensureVisible(_keyOf(id));
  await core.wait();
  await core.tester.tap(_keyOf(id));
  await core.tester.tap(_keyOf(id));
  await core.wait();
}

Future<void> _press(Core core, String id) async {
  // The page first ends its scroll to a field that was typed in.
  await core.wait(const Duration(milliseconds: 300));
  await core.tester.ensureVisible(_keyOf(id));
  await core.wait();
  await core.tester.tap(_keyOf(id));
  await core.wait();
}

const _secret = 'correct horse';

Future<void> _fill(Core core, {String name = 'Kim', String email = 'kim@example.test', String word = _secret}) async {
  await core.tester.enterText(_editor('member.name'), name);
  await core.tester.enterText(_editor('member.email'), email);
  await core.tester.enterText(_editor('member.password'), word);
  await core.wait();
}

const _add = 'POST /api/v1/invites';
const _again = 'POST /api/v1/invites/kim/resend';
const _withdraw = 'DELETE /api/v1/invites/kim';
const _handOver = 'PUT /api/v1/household/owner';
const _remove = 'DELETE /api/v1/members/noor';
const _wait = 'Too many invites sent just now. Wait a little and try again.';

void main() {
  setUpAll(loadFonts);

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    screenTest('$name: the owner sees the members, then the waiting invites, with the keys', (core) async {
      final tester = core.tester;
      await _open(
        core,
        members: [sam, noor, lee],
        invites: [
          kim,
          invite('robin', 'Robin', expiresAt: '2001-01-01T00:00:00Z'),
        ],
      );
      expect(_rows(tester), ['sam', 'noor', 'lee', 'kim', 'robin']);
      expect(find.descendant(of: byId('row.member.sam'), matching: find.text('YOU')), findsOneWidget);
      expect(find.descendant(of: byId('row.member.sam'), matching: find.text('OWNER')), findsOneWidget);
      expect(_keyOf('member.remove.sam'), findsNothing);
      expect(tester.getSemantics(_keyOf('member.remove.noor')).label, 'Remove Noor');
      expect(_inPanel('kim@example.test'), findsOneWidget);
      expect(_inPanel('Link good until Saturday 10 January 2099'), findsOneWidget);
      expect(
        find.descendant(of: byId('row.invite.robin'), matching: find.text('The link has run out.')),
        findsOneWidget,
      );
      expect(tester.getSemantics(_keyOf('invite.resend.kim')).label, 'Send again to Kim');
      expect(tester.getSemantics(_keyOf('invite.withdraw.kim')).label, 'Withdraw the invite for Kim');
      expectWordsApart(tester, within: _panel);
    }, size: size);
  }

  screenTest('a name and an address of any length stay inside the panel, in French', (core) async {
    await _open(
      core,
      members: [sam, listed('noor', 'N' * 80)],
      invites: [invite('kim', 'Maximilienne-Alexandrine de la Fontaine-Beauregard', deliveryFailed: true)],
      me: member(language: 'fr'),
    );
    expectWordsApart(core.tester, within: _panel);
    expect(core.tester.takeException(), isNull);
  }, size: phone);

  screenTest('the add form asks for a name, an email and last the password, with its reason', (core) async {
    await _open(core);
    final tops = [
      for (final id in ['field.member.name', 'field.member.email', 'field.member.password', 'button.member.add'])
        core.tester.getTopLeft(byId(id)).dy,
    ];
    expect(tops, [...tops]..sort());
    final password = core.tester.getSemantics(byId('field.member.password')).getSemanticsData();
    expect(password.label, 'Your password');
    expect(password.hint, 'Asked again because this opens a new way into your household.');
    expect(password.flagsCollection.isObscured, isTrue);
  });

  screenTest('the keyboard learns nothing of the password', (core) async {
    await _open(core);
    expect(await isLearnedFrom(core, 'member.password'), isFalse);
  });

  screenTest('another member sees the list only, and the invites are never asked for', (core) async {
    await _open(core, me: notTheOwner());
    expect(_rows(core.tester), ['sam', 'noor']);
    expect(find.descendant(of: byId('row.member.sam'), matching: find.text('OWNER')), findsOneWidget);
    expect(find.descendant(of: byId('row.member.noor'), matching: find.text('YOU')), findsOneWidget);
    expect(_keyOf('member.remove.sam'), findsNothing);
    expect(byId('field.member.name'), findsNothing);
    core.socket.say('invites.changed');
    await core.wait();
    expect(core.server.count('GET /api/v1/invites'), 0);
  });

  screenTest('the lists follow live, and what is typed in the form stays', (core) async {
    final lists = await _open(core, invites: [kim]);
    await core.tester.enterText(
      find.descendant(of: byId('field.member.name'), matching: find.byType(EditableText)),
      'Ki',
    );
    lists
      ..members = [sam, noor, lee]
      ..invites = [];
    core.socket
      ..say('members.changed')
      ..say('invites.changed');
    await core.wait();
    expect(_rows(core.tester), ['sam', 'noor', 'lee']);
    expect(_inPanel('Ki'), findsOneWidget);
  });

  screenTest('a row that goes gives the keyboard to its neighbour, and the last one to the name', (core) async {
    final lists = await _open(core, members: [sam, noor, lee], invites: [kim, robin]);
    await _focus(core, 'button.member.remove.noor');
    lists.members = [sam, lee];
    core.socket.say('members.changed');
    await core.wait();
    expect(_hasFocus('button.member.remove.lee'), isTrue);

    await _focus(core, 'button.invite.withdraw.robin');
    lists.invites = [kim];
    core.socket.say('invites.changed');
    await core.wait();
    expect(_hasFocus('button.invite.withdraw.kim'), isTrue);

    lists.invites = [];
    core.socket.say('invites.changed');
    await core.wait();
    expect(_hasFocus('field.member.name'), isTrue);
  });

  screenTest('a row that goes leaves the keyboard alone when it is elsewhere', (core) async {
    final lists = await _open(core, invites: [kim]);
    await core.tester.showKeyboard(
      find.descendant(of: byId('field.member.email'), matching: find.byType(EditableText)),
    );
    await core.wait();
    lists.invites = [];
    core.socket.say('invites.changed');
    await core.wait();
    expect(_hasFocus('field.member.email'), isTrue);
  });

  screenTest('an email that had failed before is on its row, and not said', (core) async {
    await _open(core, invites: [invite('kim', 'Kim', deliveryFailed: true), robin]);
    await core.wait(const Duration(milliseconds: 200));
    expect(find.descendant(of: byId('row.invite.kim'), matching: find.text(_failedLine)), findsOneWidget);
    expect(_inPanel(_failedLine), findsOneWidget);
    expect(core.tester.getSemantics(_keyOf('invite.resend.kim')).hint, _failedLine);
    expect(core.tester.getSemantics(_keyOf('invite.resend.robin')).hint, isEmpty);
    expect(saidIn(core.tester), isEmpty);
  });

  screenTest('emails that fail live are said once, by name, and the line goes when the server says so', (core) async {
    final lists = await _open(core, invites: [kim, robin]);
    lists.invites = [invite('kim', 'Kim', deliveryFailed: true), invite('robin', 'Robin', deliveryFailed: true)];
    core.socket.say('invites.changed');
    await core.wait();
    await core.wait(const Duration(milliseconds: 200));
    const said =
        'The email to Kim could not be sent. You can try again. The email to Robin could not be sent. You can try again.';
    expect(saidIn(core.tester), [said]);
    expect(_inPanel(_failedLine), findsNWidgets(2));
    lists.invites = [invite('kim', 'Kim', deliveryFailed: true), robin];
    core.socket.say('invites.changed');
    await core.wait();
    await core.wait(const Duration(milliseconds: 200));
    expect(saidIn(core.tester), isEmpty, reason: 'the failure that is still there is not said again');
    expect(_inPanel(_failedLine), findsOneWidget);
  });

  screenTest('the link runs out by itself while the screen is open', (core) async {
    final soon = core.time.now().toUtc().add(const Duration(seconds: 90)).toIso8601String();
    await _open(core, invites: [invite('kim', 'Kim', expiresAt: soon)]);
    expect(_inPanel('The link has run out.'), findsNothing);
    await core.wait(const Duration(minutes: 1));
    await core.wait(const Duration(minutes: 1));
    expect(_inPanel('The link has run out.'), findsOneWidget);
  });

  screenTest('the members load, fail, and come back; Try again keeps the focus until then', (core) async {
    final again = Held();
    var failing = true;
    await _open(core, more: {'GET /api/v1/members': (request) => failing ? refusal(403, 'internal') : again(request)});
    expect(_inPanel('The members could not be loaded.'), findsOneWidget);
    failing = false;
    final before = core.server.count('GET /api/v1/members');
    await _focus(core, 'button.members.retry');
    await core.tester.tap(byId('button.members.retry'));
    await core.tester.tap(byId('button.members.retry'), warnIfMissed: false);
    await core.wait();
    expect(core.server.count('GET /api/v1/members'), before + 1);
    expect(_hasFocus('button.members.retry'), isTrue);
    again.answer(json(200, [sam, noor]));
    await core.wait();
    expect(_rows(core.tester), ['sam', 'noor']);
    expect(_hasFocus('field.member.name'), isTrue);
  });

  screenTest('invites that could not be read say so beside the members, and come back', (core) async {
    var failing = true;
    await _open(
      core,
      more: {
        'GET /api/v1/invites': (_) => failing ? refusal(403, 'internal') : json(200, [kim]),
      },
    );
    expect(_inPanel('The waiting invites could not be loaded.'), findsOneWidget);
    expect(_rows(core.tester), ['sam', 'noor']);
    failing = false;
    await _focus(core, 'button.invites.retry');
    await core.tester.tap(byId('button.invites.retry'));
    await core.wait();
    expect(_rows(core.tester), ['sam', 'noor', 'kim']);
    expect(_inPanel('The waiting invites could not be loaded.'), findsNothing);
    expect(_hasFocus('field.member.name'), isTrue);
  });

  screenTest('the loading line shows until the members are there', (core) async {
    final members = Held();
    await _open(core, more: {'GET /api/v1/members': members.call});
    expect(_inPanel('Loading the members…'), findsOneWidget);
    members.answer(json(200, [sam]));
    await core.wait();
    expect(_inPanel('Loading the members…'), findsNothing);
    expect(_rows(core.tester), ['sam']);
  });

  screenTest('adding sends the trimmed values, empties the form, focuses the name, says it, and reads again', (
    core,
  ) async {
    final lists = await _open(core);
    core.server.handlers[_add] = (_) {
      lists.invites = [kim];
      return json(201, kim);
    };
    await _fill(core, name: '  Kim\u00a0', email: ' kim@example.test ');
    await _press(core, 'member.add');
    expect(core.server.sent.last.method, 'GET');
    final sent = core.server.sent.lastWhere((request) => request.method == 'POST');
    expect(bodyOf(sent), {'name': 'Kim', 'email': 'kim@example.test', 'password': _secret});
    expect('${core.storage.values} ${core.server.sent.map((request) => request.uri)}', isNot(contains(_secret)));
    for (final id in ['member.name', 'member.email', 'member.password']) {
      expect(_typed(core.tester, id), isEmpty, reason: id);
    }
    expect(_hasFocus('field.member.name'), isTrue);
    expect(_rows(core.tester), ['sam', 'noor', 'kim']);
    expect(saidIn(core.tester), ['Kim invited. Sending the email with the link.']);
  });

  screenTest('adding with a field left empty, or a password too long, says so and sends nothing', (core) async {
    await _open(core);
    await _press(core, 'member.add');
    expect(_inPanel('A name needs at least one visible character, up to 80.'), findsOneWidget);
    expect(_hasFocus('field.member.name'), isTrue);
    await core.tester.enterText(_editor('member.name'), 'Kim');
    await core.wait();
    expect(_inPanel('A name needs at least one visible character, up to 80.'), findsNothing);
    await _press(core, 'member.add');
    expect(_inPanel('That does not look like an email address.'), findsOneWidget);
    expect(_hasFocus('field.member.email'), isTrue);
    await _fill(core, word: '');
    await _press(core, 'member.add');
    expect(_inPanel('Type your password to go on.'), findsOneWidget);
    expect(_hasFocus('field.member.password'), isTrue);
    await _fill(core, word: 'x' * 257);
    await _press(core, 'member.add');
    expect(_inPanel('That password is too long. Use at most 256 characters.'), findsOneWidget);
    expect(core.server.count(_add), 0);
  });

  for (final (status, code, note, field) in [
    (422, 'invalid_name', 'Server words.', 'name'),
    (422, 'invalid_email', 'That does not look like an email address.', 'email'),
    (409, 'already_invited', 'Already invited. Use Send again on their invite.', 'email'),
    (409, 'household_full', 'A household holds up to five people for now.', 'email'),
    (429, 'too_many_requests', _wait, 'email'),
    (429, 'invite_daily_limit', 'No more invites can be sent from this household today. Try again tomorrow.', 'email'),
    (429, 'a_new_limit', _wait, 'email'),
    (500, 'internal', 'That did not work. Try again in a moment.', 'email'),
  ]) {
    screenTest('adding refused ($code): a note at the $field, and what was typed stays', (core) async {
      await _open(core, more: {_add: (_) => refusal(status, code)});
      await _fill(core);
      await _press(core, 'member.add');
      expect(find.descendant(of: byId('note.field.member.$field'), matching: find.text(note)), findsOneWidget);
      expect(_hasFocus('field.member.$field'), isTrue);
      expect(_typed(core.tester, 'member.name'), 'Kim');
      expect(_typed(core.tester, 'member.email'), 'kim@example.test');
    });
  }

  for (final field in ['name', 'email', 'password']) {
    screenTest('"Already invited" goes when the $field is changed', (core) async {
      await _open(core, more: {_add: (_) => refusal(409, 'already_invited')});
      await _fill(core);
      await _press(core, 'member.add');
      const note = 'Already invited. Use Send again on their invite.';
      expect(find.text(note), findsOneWidget);
      await core.tester.enterText(_editor('member.$field'), 'something else');
      await core.wait();
      expect(find.text(note), findsNothing);
    });
  }

  screenTest('"Already invited" goes when the form is sent again', (core) async {
    final held = Held();
    await _open(core, more: {_add: (_) => refusal(409, 'already_invited')});
    await _fill(core);
    await _press(core, 'member.add');
    core.server.handlers[_add] = held.call;
    await _press(core, 'member.add');
    expect(find.text('Already invited. Use Send again on their invite.'), findsNothing);
    held.answer(json(200, kim));
    await core.wait();
  });

  for (final (what, key, request, answer) in [
    ('Send again', 'invite.resend.kim', _again, json(200, kim)),
    ('Withdraw', 'invite.withdraw.kim', _withdraw, noContent()),
  ]) {
    screenTest('"Already invited" goes when $what succeeds', (core) async {
      await _open(core, invites: [kim], more: {_add: (_) => refusal(409, 'already_invited'), request: (_) => answer});
      await _fill(core);
      await _press(core, 'member.add');
      expect(find.text('Already invited. Use Send again on their invite.'), findsOneWidget);
      await _press(core, key);
      expect(find.text('Already invited. Use Send again on their invite.'), findsNothing);
    });
  }

  for (final (status, code, note) in [
    (422, 'wrong_password', "That password isn't right. Check it and try again."),
    (429, 'too_many_attempts', 'Server words.'),
  ]) {
    screenTest('the password refused ($code): it goes and takes the focus, the rest stays, still signed in', (
      core,
    ) async {
      await _open(core, more: {_add: (_) => refusal(status, code)});
      await _fill(core);
      await _press(core, 'member.add');
      expect(find.descendant(of: byId('note.field.member.password'), matching: find.text(note)), findsOneWidget);
      expect(_typed(core.tester, 'member.password'), isEmpty);
      expect(_hasFocus('field.member.password'), isTrue);
      expect(_typed(core.tester, 'member.name'), 'Kim');
      expect(_typed(core.tester, 'member.email'), 'kim@example.test');
      expect(_panel, findsOneWidget);
    });
  }

  for (final (name, answer) in [
    ('an invite', () => json(201, kim)),
    ('a wrong password', () => refusal(422, 'wrong_password')),
    ('a wait', () => refusal(429, 'too_many_attempts')),
  ]) {
    screenTest('after $name, undo does not bring the password back', (core) async {
      await _open(core, more: {_add: (_) => answer()});
      await _fill(core);
      await typePassword(core, 'member.password', _secret);
      await _press(core, 'member.add');
      expect(core.server.count(_add), 1);
      expect(await undoneIn(core, 'member.password'), isEmpty);
    });
  }

  screenTest('after an invite, the name takes the focus once it can be typed in', (core) async {
    final held = Held();
    await _open(core, more: {_add: held.call});
    await _fill(core);
    await _press(core, 'member.add');
    EditableText name() => core.tester.widget<EditableText>(_editor('member.name'));
    expect(name().readOnly, isTrue);
    final node = name().focusNode;
    bool? readOnly;
    void look() => node.hasFocus ? readOnly ??= name().readOnly : null;
    node.addListener(look);
    addTearDown(() => node.removeListener(look));
    held.answer(json(201, kim));
    await core.wait(const Duration(seconds: 1));
    expect(readOnly, isFalse, reason: 'a browser keeps a field read-only that had the focus too early');
  });

  for (final (name, answer) in [('sent', json(201, kim)), ('refused', refusal(422, 'wrong_password'))]) {
    screenTest('an invite that was $name leaves the focus in the field that the person went on to', (core) async {
      final held = Held();
      await _open(core, more: {_add: held.call});
      await _fill(core);
      await _press(core, 'member.add');
      await core.tester.showKeyboard(_editor('member.email'));
      held.answer(answer);
      await core.wait(const Duration(seconds: 1));
      expect(core.tester.widget<EditableText>(_editor('member.email')).focusNode.hasFocus, isTrue);
    });
  }

  screenTest('after an invite, the browser is not told that the form is done, which would close the field in use', (
    core,
  ) async {
    final held = Held();
    final router = await _open(core, more: {_add: held.call}).then((_) => core.container.read(routerProvider));
    await _fill(core);
    await _press(core, 'member.add');
    core.tester.testTextInput.log.clear();
    held.answer(json(201, kim));
    await core.wait(const Duration(seconds: 1));
    // The browser answers this by closing the text field in use, whichever it is.
    bool ended() => core.tester.testTextInput.log.any((call) => call.method == 'TextInput.finishAutofillContext');
    expect(ended(), isFalse);
    router.go('/upcoming');
    await core.wait(const Duration(seconds: 1));
    expect(ended(), isTrue, reason: 'the browser forgets the password when the form goes');
  });

  screenTest('after Enter and a wrong password, the next one can be typed at once', (core) async {
    await _open(core, more: {_add: (_) => refusal(422, 'wrong_password')});
    await _fill(core);
    await typePassword(core, 'member.password', 'not it');
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(_typed(core.tester, 'member.password'), isEmpty);
    expect(_hasFocus('field.member.password'), isTrue);
    expect(await typedOnIn(core, 'member.password', _secret), _secret);
  });

  screenTest('one press, one request: Add member twice, then Enter', (core) async {
    final held = Held();
    await _open(core, more: {_add: held.call});
    await _fill(core);
    await _pressTwice(core, 'member.add');
    await core.tester.showKeyboard(_editor('member.password'));
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(core.server.count(_add), 1);
    expect(_isBusy(core.tester, 'member.add'), isTrue);
    held.answer(json(201, kim));
    await core.wait();
    expect(core.server.count(_add), 1);
    expect(_isBusy(core.tester, 'member.add'), isFalse);
  });

  screenTest('an invite that is answered late leaves the focus where the owner went on to', (core) async {
    final held = Held();
    await _open(core, invites: [robin], more: {_add: held.call});
    await _fill(core);
    await _press(core, 'member.add');
    await _focus(core, 'button.invite.resend.robin');
    held.answer(json(201, kim));
    await core.wait();
    expect(_hasFocus('button.invite.resend.robin'), isTrue);
  });

  for (final (code, field) in [('household_full', 'email'), ('wrong_password', 'password')]) {
    screenTest('a refusal that comes late ($code) shows its note and leaves the focus too', (core) async {
      final held = Held();
      await _open(core, invites: [robin], more: {_add: held.call});
      await _fill(core);
      await _press(core, 'member.add');
      await _focus(core, 'button.invite.resend.robin');
      held.answer(refusal(422, code));
      await core.wait();
      expect(find.descendant(of: byId('note.field.member.$field'), matching: find.byType(Note)), findsOneWidget);
      expect(_hasFocus('button.invite.resend.robin'), isTrue);
    });
  }

  screenTest('an answer for an earlier session says nothing and reads nothing for the next member', (core) async {
    final held = Held();
    await _open(core, more: {_add: held.call});
    await _fill(core);
    await _press(core, 'member.add');
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'bea'));
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'bea'));
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    await core.done(core.session.signOut());
    await core.wait();
    await core.done(core.session.signIn(email: 'bea@example.test', password: 'another'));
    await core.wait();
    final reads = core.server.requests.length;
    held.answer(json(201, kim));
    await core.wait();
    expect(core.server.requests.length, reads);
    expect(find.textContaining('Kim invited'), findsNothing);
  });

  screenTest('Send again: one request, the focus stays, and it is said', (core) async {
    final held = Held();
    await _open(core, invites: [kim], more: {_again: held.call});
    await _focus(core, 'button.invite.resend.kim');
    await _pressTwice(core, 'invite.resend.kim');
    expect(core.server.count(_again), 1);
    expect(_isBusy(core.tester, 'invite.resend.kim'), isTrue);
    expect(_isBusy(core.tester, 'invite.withdraw.kim'), isFalse);
    held.answer(json(200, kim));
    await core.wait();
    expect(saidIn(core.tester), ['Sending the invite to Kim again.']);
    expect(_hasFocus('button.invite.resend.kim'), isTrue);
    expect(core.server.count(_again), 1);
  });

  for (final (status, code, note) in [
    (429, 'too_many_requests', _wait),
    (429, 'invite_daily_limit', 'No more invites can be sent from this household today. Try again tomorrow.'),
    (404, 'invite_not_found', "That invite isn't waiting anymore."),
    (503, 'unavailable', 'Server words.'),
    (500, 'internal', 'That did not work. Try again in a moment.'),
  ]) {
    screenTest('Send again refused ($code) says so under the list', (core) async {
      await _open(core, invites: [kim], more: {_again: (_) => refusal(status, code)});
      await _press(core, 'invite.resend.kim');
      expect(find.descendant(of: byId('note.members.invites'), matching: find.text(note)), findsOneWidget);
    });
  }

  screenTest('the note under the list is about the latest request only', (core) async {
    final held = Held();
    await _open(core, invites: [kim], more: {_again: held.call, _add: (_) => json(201, robin)});
    await _press(core, 'invite.resend.kim');
    await _fill(core, name: 'Robin', email: 'robin@example.test');
    await _press(core, 'member.add');
    held.answer(refusal(429, 'too_many_requests'));
    await core.wait();
    expect(_inPanel(_wait), findsNothing);
    core.server.handlers[_again] = (_) => refusal(429, 'too_many_requests');
    await _press(core, 'invite.resend.kim');
    expect(_inPanel(_wait), findsOneWidget);
    await _fill(core, name: 'Robin', email: 'robin@example.test');
    await _press(core, 'member.add');
    expect(_inPanel(_wait), findsNothing);
  });

  screenTest('Withdraw: at once, one request, said, and the focus goes to the next invite, then to the name', (
    core,
  ) async {
    final held = Held();
    final lists = await _open(
      core,
      invites: [kim, robin],
      more: {_withdraw: held.call, 'DELETE /api/v1/invites/robin': (_) => noContent()},
    );
    await _pressTwice(core, 'invite.withdraw.kim');
    expect(byId('dialog.member.remove'), findsNothing);
    expect(core.server.count(_withdraw), 1);
    lists.invites = [robin];
    held.answer(noContent());
    await core.wait();
    expect(_rows(core.tester), ['sam', 'noor', 'robin']);
    expect(_hasFocus('button.invite.resend.robin'), isTrue);
    expect(saidIn(core.tester), ['Invite for Kim withdrawn.']);
    lists.invites = [];
    await _press(core, 'invite.withdraw.robin');
    expect(_hasFocus('field.member.name'), isTrue);
  });

  screenTest('Withdraw an invite that has gone already: a note says so, not that it was withdrawn', (core) async {
    final lists = await _open(core, invites: [kim, robin], more: {_withdraw: (_) => refusal(404, 'invite_not_found')});
    lists.invites = [robin];
    await _press(core, 'invite.withdraw.kim');
    expect(_rows(core.tester), ['sam', 'noor', 'robin']);
    expect(_inPanel("That invite isn't waiting anymore."), findsOneWidget);
    expect(saidIn(core.tester), isEmpty);
    expect(_hasFocus('button.invite.resend.robin'), isTrue);
  });

  screenTest('a withdrawal that the server cannot do now says why, in its words', (core) async {
    await _open(core, invites: [kim], more: {_withdraw: (_) => refusal(503, 'unavailable')});
    await _press(core, 'invite.withdraw.kim');
    expect(_inPanel('Server words.'), findsOneWidget);
    expect(_rows(core.tester), ['sam', 'noor', 'kim']);
    expect(saidIn(core.tester), isEmpty);
  });

  screenTest('a withdrawal that is answered late leaves the focus where the owner went on to', (core) async {
    final held = Held();
    final lists = await _open(core, invites: [kim], more: {_withdraw: held.call});
    await _press(core, 'invite.withdraw.kim');
    await core.tester.showKeyboard(_editor('member.email'));
    await core.wait();
    lists.invites = [];
    held.answer(noContent());
    await core.wait();
    expect(_rows(core.tester), ['sam', 'noor']);
    expect(_hasFocus('field.member.email'), isTrue);
  });

  screenTest('Remove asks first, and Keep sends nothing', (core) async {
    await _open(core);
    await _pressTwice(core, 'member.remove.noor');
    expect(byId('dialog.member.remove'), findsOneWidget);
    expect(find.text('Remove Noor?'), findsOneWidget);
    expect(
      find.text(
        'Noor will no longer be able to sign in. Their tasks stay, with nobody on them. This cannot be undone.',
      ),
      findsOneWidget,
    );
    await core.tester.tap(_keyOf('member.remove.keep'));
    await core.wait();
    expect(byId('dialog.member.remove'), findsNothing);
    expect(core.server.count(_remove), 0);
    expect(_hasFocus('button.member.remove.noor'), isTrue);
  });

  screenTest('confirmed: one request, the dialog closes, it is said, and the focus goes to the next Remove', (
    core,
  ) async {
    final held = Held();
    final lists = await _open(core, members: [sam, noor, lee], more: {_remove: held.call});
    await _press(core, 'member.remove.noor');
    await core.tester.tap(_keyOf('member.remove.confirm'));
    await core.tester.tap(_keyOf('member.remove.confirm'));
    await core.wait();
    expect(byId('dialog.member.remove'), findsOneWidget);
    lists.members = [sam, lee];
    held.answer(noContent());
    await core.wait();
    expect(core.server.count(_remove), 1);
    expect(byId('dialog.member.remove'), findsNothing);
    expect(_rows(core.tester), ['sam', 'lee']);
    expect(_hasFocus('button.member.remove.lee'), isTrue);
    expect(saidIn(core.tester), ['Noor removed.']);
  });

  screenTest('a refused removal keeps the dialog, with a note; one already gone counts as removed', (core) async {
    final lists = await _open(core, more: {_remove: (_) => refusal(500, 'internal')});
    await _press(core, 'member.remove.noor');
    await core.tester.tap(_keyOf('member.remove.confirm'));
    await core.wait();
    expect(
      find.descendant(
        of: byId('dialog.member.remove'),
        matching: find.text('That did not work. Try again in a moment.'),
      ),
      findsOneWidget,
    );
    core.server.handlers[_remove] = (_) => refusal(404, 'member_not_found');
    lists.members = [sam];
    await core.tester.tap(_keyOf('member.remove.confirm'));
    await core.wait();
    expect(byId('dialog.member.remove'), findsNothing);
    expect(_rows(core.tester), ['sam']);
    expect(_hasFocus('field.member.name'), isTrue);
  });

  screenTest('a member removed elsewhere closes the dialog about them, but not before an answer on its way', (
    core,
  ) async {
    final held = Held();
    final lists = await _open(core, members: [sam, noor, lee], more: {_remove: held.call});
    await _press(core, 'member.remove.lee');
    lists.members = [sam, noor];
    core.socket.say('members.changed');
    await core.wait();
    expect(byId('dialog.member.remove'), findsNothing);
    expect(_hasFocus('field.member.name'), isTrue);

    await _press(core, 'member.remove.noor');
    await core.tester.tap(_keyOf('member.remove.confirm'));
    await core.wait();
    lists.members = [sam];
    core.socket.say('members.changed');
    await core.wait();
    expect(byId('dialog.member.remove'), findsOneWidget);
    held.answer(refusal(503, 'unavailable'));
    await core.wait();
    expect(byId('dialog.member.remove'), findsNothing);
    expect(_hasFocus('field.member.name'), isTrue);
  });

  /// The answer of a handover: Sam is an ordinary member from now on.
  Map<String, Object?> handedOver() {
    final me = member();
    return {
      ...me,
      'version': (me['version']! as int) + 1,
      'member': {...me['member']! as Map<String, Object?>, 'owner': false},
    };
  }

  final newRoles = [listed('sam', 'Sam', colour: 'yellow'), listed('noor', 'Noor', owner: true)];

  Future<void> typeInDialog(Core core, String word) async {
    await core.tester.enterText(_editor('member.make-owner.password'), word);
    await core.wait();
  }

  for (final size in [phone, computer]) {
    screenTest('Make owner at ${size.width}px: one request with the password, then the keys of the owner go', (
      core,
    ) async {
      final held = Held();
      final lists = await _open(core, invites: [kim], more: {_handOver: held.call});
      expect(core.tester.getSemantics(_keyOf('member.make-owner.noor')).label, 'Make Noor the owner');
      expect(_keyOf('member.make-owner.sam'), findsNothing);
      await _pressTwice(core, 'member.make-owner.noor');
      expect(byId('dialog.member.make-owner'), findsOneWidget);
      expect(find.text('Make Noor the owner?'), findsOneWidget);
      expect(await isLearnedFrom(core, 'member.make-owner.password'), isFalse);
      await typeInDialog(core, _secret);
      await core.tester.tap(_keyOf('member.make-owner.confirm'));
      await core.tester.tap(_keyOf('member.make-owner.confirm'));
      await core.wait();
      expect(core.server.count(_handOver), 1);
      expect(_isBusy(core.tester, 'member.make-owner.confirm'), isTrue);
      expect(bodyOf(core.server.sent.lastWhere((request) => request.method == 'PUT')), {
        'member_id': 'noor',
        'password': _secret,
      });
      lists.members = newRoles;
      held.answer(json(200, handedOver()));
      await core.wait();
      expect(byId('dialog.member.make-owner'), findsNothing);
      expect(find.descendant(of: byId('row.member.noor'), matching: find.text('OWNER')), findsOneWidget);
      expect(find.descendant(of: byId('row.member.sam'), matching: find.text('OWNER')), findsNothing);
      expect(_rows(core.tester), isNot(contains('kim')));
      expect(_keyOf('member.make-owner.noor'), findsNothing);
      expect(_keyOf('member.remove.noor'), findsNothing);
      expect(byId('field.member.name'), findsNothing);
      await core.wait(const Duration(milliseconds: 200));
      expect(saidIn(core.tester), contains('Noor is now the owner.'));
    }, size: size);
  }

  screenTest('Stay the owner sends nothing, and the focus goes back', (core) async {
    await _open(core);
    await _press(core, 'member.make-owner.noor');
    await core.tester.tap(_keyOf('member.make-owner.keep'));
    await core.wait();
    expect(byId('dialog.member.make-owner'), findsNothing);
    expect(core.server.count(_handOver), 0);
    expect(_hasFocus('button.member.make-owner.noor'), isTrue);
  });

  for (final (status, code, words, atField) in [
    (422, 'wrong_password', "That password isn't right. Check it and try again.", true),
    (429, 'too_many_attempts', 'Server words.', true),
    (429, 'too_many_requests', 'Server words.', false),
    (503, 'unavailable', 'Server words.', false),
    (500, 'internal', 'That did not work. Try again in a moment.', false),
  ]) {
    screenTest('a refused handover ($code) keeps the dialog and says why', (core) async {
      await _open(core, more: {_handOver: (_) => refusal(status, code)});
      await _press(core, 'member.make-owner.noor');
      await typeInDialog(core, _secret);
      await core.tester.tap(_keyOf('member.make-owner.confirm'));
      await core.wait();
      final note = atField ? 'note.field.member.make-owner.password' : 'note.dialog.member.make-owner';
      expect(find.descendant(of: byId(note), matching: find.text(words)), findsOneWidget);
      expect(_typed(core.tester, 'member.make-owner.password'), atField ? isEmpty : _secret);
      expect(_keyOf('member.remove.noor'), findsOneWidget);
    });
  }

  screenTest('a handover without a password is not sent', (core) async {
    await _open(core);
    await _press(core, 'member.make-owner.noor');
    await core.tester.tap(_keyOf('member.make-owner.confirm'));
    await core.wait();
    expect(find.text('Type your password to go on.'), findsOneWidget);
    expect(core.server.count(_handOver), 0);
  });

  screenTest('who becomes the owner elsewhere gets the keys, the invites and the form at once', (core) async {
    final lists = await _open(core, invites: [kim], me: notTheOwner());
    expect(_keyOf('member.remove.sam'), findsNothing);
    lists.members = newRoles;
    final me = notTheOwner();
    core.socket
      ..say('me.updated', {
        'me': {
          ...me,
          'version': (me['version']! as int) + 1,
          'member': {...me['member']! as Map<String, Object?>, 'owner': true},
        },
      })
      ..say('members.changed');
    await core.wait();
    // The invites are asked for from now on.
    await core.wait();
    expect(_keyOf('member.make-owner.sam'), findsOneWidget);
    expect(_keyOf('member.remove.sam'), findsOneWidget);
    expect(_rows(core.tester), ['sam', 'noor', 'kim']);
    expect(byId('field.member.name'), findsOneWidget);
  });

  for (final language in ['en', 'fr', 'es']) {
    screenTest('two keys on a row and the open dialog fit a small phone in $language', (core) async {
      await _open(
        core,
        members: [sam, listed('noor', 'Maximilienne-Alexandrine de la Fontaine-Beauregard')],
        me: member(language: language),
      );
      expectWordsApart(core.tester, within: _panel);
      await _press(core, 'member.make-owner.noor');
      expectWordsApart(core.tester, within: byId('dialog.member.make-owner'));
      expect(core.tester.takeException(), isNull);
    }, size: const Size(320, 640));
  }

  final safeNoor = listed('noor', 'Noor', twoStep: true);
  const turnOff = 'POST /api/v1/members/noor/two-step-removal';

  screenTest('a member with two-step sign-in has a tag, and nobody else has anything', (core) async {
    await _open(
      core,
      members: [listed('sam', 'Sam', owner: true, twoStep: true), safeNoor, listed('lee', 'Lee', twoStep: false)],
    );
    Finder tag(String id) => find.descendant(of: byId('row.member.$id'), matching: find.text('TWO-STEP SIGN-IN'));
    expect(tag('sam'), findsOneWidget);
    expect(tag('noor'), findsOneWidget);
    expect(tag('lee'), findsNothing);
    // Never on the owner's own row, and only where it is on.
    expect(_keyOf('member.two-step.noor'), findsOneWidget);
    expect(_keyOf('member.two-step.sam'), findsNothing);
    expect(_keyOf('member.two-step.lee'), findsNothing);
  });

  screenTest('an ordinary member sees the tag and no key', (core) async {
    await _open(core, members: [listed('sam', 'Sam', owner: true, twoStep: true), safeNoor], me: notTheOwner());
    expect(find.text('TWO-STEP SIGN-IN'), findsNWidgets(2));
    expect(_keyOf('member.two-step.sam'), findsNothing);
    expect(_keyOf('member.two-step.noor'), findsNothing);
  });

  for (final size in [phone, computer]) {
    screenTest('the owner turns it off for a member at ${size.width}px, with one request', (core) async {
      final held = Held();
      final lists = await _open(core, members: [sam, safeNoor], more: {turnOff: held.call});
      expect(core.tester.getSemantics(_keyOf('member.two-step.noor')).label, 'Turn off two-step sign-in for Noor');
      await _pressTwice(core, 'member.two-step.noor');
      expect(byId('dialog.member.two-step'), findsOneWidget);
      expect(find.text('Turn off two-step sign-in for Noor?'), findsOneWidget);
      expect(await isLearnedFrom(core, 'member.two-step.password'), isFalse);
      await core.tester.tap(_keyOf('member.two-step.confirm'));
      await core.wait();
      expect(find.text('Type your password to go on.'), findsOneWidget);
      await core.tester.enterText(_editor('member.two-step.password'), _secret);
      await core.tester.tap(_keyOf('member.two-step.confirm'));
      await core.tester.tap(_keyOf('member.two-step.confirm'));
      await core.wait();
      expect(core.server.count(turnOff), 1);
      expect(bodyOf(core.server.sent.lastWhere((request) => request.method == 'POST')), {'password': _secret});
      lists.members = [sam, noor];
      core.socket.say('members.changed');
      await core.wait();
      held.answer(noContent());
      await core.wait();
      await core.wait(const Duration(milliseconds: 200));
      expect(byId('dialog.member.two-step'), findsNothing);
      expect(_keyOf('member.two-step.noor'), findsNothing);
      expect(find.text('TWO-STEP SIGN-IN'), findsNothing);
      expect(saidIn(core.tester), contains('Two-step sign-in is off for Noor.'));
      expect(_hasFocus('button.member.make-owner.noor'), isTrue);
    }, size: size);
  }

  screenTest('"Keep it" sends nothing, and a refused password keeps the dialog', (core) async {
    await _open(core, members: [sam, safeNoor], more: {turnOff: (_) => refusal(422, 'wrong_password')});
    await _press(core, 'member.two-step.noor');
    await core.tester.tap(_keyOf('member.two-step.keep'));
    await core.wait();
    expect(core.server.count(turnOff), 0);
    await _press(core, 'member.two-step.noor');
    await core.tester.enterText(_editor('member.two-step.password'), _secret);
    await core.tester.tap(_keyOf('member.two-step.confirm'));
    await core.wait();
    expect(find.text("That password isn't right. Check it and try again."), findsOneWidget);
    expect(_typed(core.tester, 'member.two-step.password'), isEmpty);
  });

  screenTest('it was off already: the list is read again and the key goes', (core) async {
    final lists = await _open(core, members: [sam, safeNoor], more: {turnOff: (_) => refusal(409, 'two_step_off')});
    await _press(core, 'member.two-step.noor');
    await core.tester.enterText(_editor('member.two-step.password'), _secret);
    lists.members = [sam, noor];
    await core.tester.tap(_keyOf('member.two-step.confirm'));
    await core.wait();
    await core.wait();
    expect(_keyOf('member.two-step.noor'), findsNothing);
    expect(byId('dialog.member.two-step'), findsNothing);
  });

  for (final language in ['en', 'fr', 'es']) {
    for (final (width, scale) in [(375.0, 1.0), (320.0, 1.0), (375.0, 3.12)]) {
      screenTest('three keys and the tag fit ${width}px in $language, $scale times as large', (core) async {
        core.tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _open(
          core,
          members: [sam, listed('noor', 'Maximilienne-Alexandrine', twoStep: true)],
          me: member(language: language),
        );
        expectWordsApart(core.tester, within: _panel);
        await _press(core, 'member.two-step.noor');
        expectWordsApart(core.tester, within: byId('dialog.member.two-step'));
        expect(core.tester.takeException(), isNull);
      }, size: Size(width, 6000));
    }
  }
}
