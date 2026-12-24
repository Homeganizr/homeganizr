import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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

String _said(WidgetTester tester) => tester.getSemantics(byId('said.members')).label;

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
    expect(_said(core.tester), isEmpty);
  });

  screenTest('emails that fail live are said once, by name, and the line goes when the server says so', (core) async {
    final lists = await _open(core, invites: [kim, robin]);
    lists.invites = [invite('kim', 'Kim', deliveryFailed: true), invite('robin', 'Robin', deliveryFailed: true)];
    core.socket.say('invites.changed');
    await core.wait();
    await core.wait(const Duration(milliseconds: 200));
    const said =
        'The email to Kim could not be sent. You can try again. The email to Robin could not be sent. You can try again.';
    expect(_said(core.tester), said);
    expect(_inPanel(_failedLine), findsNWidgets(2));
    lists.invites = [invite('kim', 'Kim', deliveryFailed: true), robin];
    core.socket.say('invites.changed');
    await core.wait();
    await core.wait(const Duration(milliseconds: 200));
    expect(_said(core.tester), said, reason: 'the failure that is still there is not said again');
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
}
