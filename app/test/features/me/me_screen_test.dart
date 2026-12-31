import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/before_sign_out.dart';
import 'package:homeganizr/core/session/not_saved.dart';

import '../agents_entries.dart' as agents;
import '../frame_entries.dart';
import '../support.dart';

const _parts = [
  'profile',
  'email',
  'password',
  'two-step',
  'language',
  'time-format',
  'devices',
  'agents',
  'delete-account',
];

/// The names of the panels, from the top.
List<String> panels(WidgetTester tester) {
  final found = [
    for (final id in _parts.reversed)
      (tester.getTopLeft(byId('section.$id')).dy, tester.getSemantics(byId('section.$id')).label),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, label) in found) label];
}

/// Something in each list, with [name] wherever a person chose the words.
void _fill(Core core, String name) {
  final lists = {
    'GET /api/v1/me/email-change': {
      'waiting': {
        'email': '$name@example.test'.toLowerCase().replaceAll(' ', ''),
        'expires_at': '2030-12-05T12:00:00Z',
      },
    },
    'GET /api/v1/agent-settings': agents.limits(off: ['delete_task']),
    'GET /api/v1/agent-connections': [agents.connection(name, lastUsed: '2030-12-02')],
    'GET /api/v1/agent-tokens': [
      agents.token(name, lastUsed: '2030-12-02'),
      agents.token('$name 2', state: 'revoked', revoked: '2030-12-03'),
    ],
    'GET /api/v1/devices': [
      for (final (id, current) in [('here', true), ('there', false)])
        {
          'id': id,
          'browser': 'firefox',
          'system': 'mac',
          'current': current,
          'signed_in': current,
          'last_used_at': '2030-12-02T12:00:00Z',
        },
    ],
  };
  for (final MapEntry(key: request, value: answer) in lists.entries) {
    core.server.handlers[request] = (_) => json(200, answer);
  }
}

/// Something of a feature that must reach the server before the session ends.
class _Job extends BeforeSignOut {
  Completer<bool>? _sending = Completer();

  void answer() {
    _sending!.complete(true);
    _sending = null;
  }

  @override
  NotSaved get kind => NotSaved.count;

  @override
  Future<bool>? send() => _sending?.future;
}

void main() {
  setUpAll(loadFonts);

  screenTest('Me shows its panels in order, numbered, and who is signed in at the foot', (core) async {
    await openApp(core, '/me', me: me());
    expect(panels(core.tester), [
      'Profile',
      'Email',
      'Password',
      'Two-step sign-in',
      'Language',
      'Time format',
      'Devices',
      'Agents',
      'Delete account',
    ]);
    for (var number = 1; number <= 9; number++) {
      expect(find.text('0$number'), findsOneWidget);
    }
    expect(find.text('10'), findsNothing);
    expect(find.textContaining('Signed in as Sam', findRichText: true), findsOneWidget);
  }, size: phone);

  for (final size in [const Size(320, 640), phone, computer]) {
    for (final (language, said) in [('en', 'Me, Sam'), ('fr', 'Moi, Sam'), ('es', 'Yo, Sam')]) {
      screenTest('the key with the initial opens Me at ${size.width}px in $language', (core) async {
        final router = await openApp(core, '/things', me: me(language: language));
        final key = byId('link.me');
        final node = core.tester.getSemantics(key);
        expect(node.label, said);
        expect(node.linkUrl, Uri.parse('/me'));
        final box = core.tester.getRect(key);
        expect(box.right, lessThanOrEqualTo(size.width));
        expect(box.shortestSide, greaterThanOrEqualTo(44));
        if (size != computer) expect(box.overlaps(core.tester.getRect(byId('link.nav.house'))), isFalse);
        await core.tester.tap(key);
        await core.wait();
        expect(addressOf(router), '/me');
        expect(core.tester.getSemantics(key).flagsCollection.isSelected, Tristate.isTrue);
        // The menu has no entry for it.
        expect(byId('link.nav.me'), findsNothing);
      }, size: size);
    }
  }

  screenTest('an address with a panel opens the screen at it', (core) async {
    await openApp(core, '/me#devices', me: me());
    await core.wait(const Duration(seconds: 1));
    final top = core.tester.getTopLeft(byId('section.devices')).dy;
    expect(top, inInclusiveRange(0, phone.height / 2));
  }, size: phone);

  for (final size in [phone, computer]) {
    screenTest('the panel of the address stays in view while the lists above it arrive, at ${size.width}px', (
      core,
    ) async {
      final held = Held();
      core.server.handlers['GET /api/v1/devices'] = held.call;
      await openApp(core, '/me#agents', me: me());
      await core.wait(const Duration(seconds: 1));
      final devices = [
        for (var i = 0; i < 6; i++)
          {
            'id': 'd$i',
            'browser': 'firefox',
            'system': 'mac',
            'current': i == 0,
            'signed_in': true,
            'last_used_at': '2030-12-02T12:00:00Z',
          },
      ];
      double top() => core.tester.getTopLeft(byId('section.agents')).dy;
      final before = top();
      while (held.waiting > 0) {
        held.answer(json(200, devices));
      }
      await core.wait(const Duration(seconds: 1));
      await core.wait();
      expect(byId('row.device.d5'), findsOneWidget);
      expect(top(), closeTo(before, 1));

      // Once the person does something, the screen is theirs.
      await core.tester.drag(byId('section.agents'), const Offset(0, 200));
      await core.wait(const Duration(seconds: 1));
      final moved = top();
      core.server.handlers['GET /api/v1/devices'] = (_) => json(200, devices.take(2).toList());
      core.socket.say('devices.changed');
      await core.wait(const Duration(seconds: 1));
      expect(top(), isNot(closeTo(before, 1)));
      expect(top(), lessThanOrEqualTo(moved));
    }, size: size);
  }

  for (final id in ['me.house', 'agents.house']) {
    screenTest('the link $id leads to House', (core) async {
      final router = await openApp(core, '/me', me: me());
      final link = byId('link.$id');
      await core.tester.ensureVisible(link);
      await core.tester.pump();
      await core.tester.tap(link);
      await core.wait();
      expect(addressOf(router), '/house');
    }, size: phone);
  }

  screenTest('two presses on Sign out send one request, and the key is busy meanwhile', (core) async {
    final held = Held();
    core.server.handlers['DELETE /api/v1/session'] = held.call;
    await openApp(core, '/me', me: me());
    final key = byId('button.me.sign-out');
    await core.tester.ensureVisible(key);
    await core.tester.pump();
    await core.tester.tap(key);
    await core.tester.tap(key);
    await core.wait();
    expect(core.server.count('DELETE /api/v1/session'), 1);
    expect(core.tester.getSemantics(key).flagsCollection.isEnabled, Tristate.isFalse);
    held.answer(noContent());
    await core.wait();
    expect(key, findsNothing);
  }, size: phone);

  screenTest('Sign out at the foot sends what waits first, as the key of the rail does', (core) async {
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    await openApp(core, '/me', me: me());
    final job = _Job();
    core.container.read(signOutJobsProvider).add(job);
    await core.tester.ensureVisible(byId('button.me.sign-out'));
    await core.tester.pump();
    await core.tester.tap(byId('button.me.sign-out'));
    await core.wait();
    expect(core.server.count('DELETE /api/v1/session'), 0);
    job.answer();
    await core.wait();
    expect(core.server.count('DELETE /api/v1/session'), 1);
  }, size: phone);

  for (final size in [const Size(320, 640), phone, computer]) {
    for (final language in ['en', 'fr', 'es']) {
      for (final name in ['Maximiliana Wolfeschlegelsteinhausen', 'M' * 60]) {
        screenTest('nothing overflows at ${size.width}px in $language for ${name.substring(0, 5)}', (core) async {
          // An overflow is an exception, which fails the test by itself.
          _fill(core, name);
          await openApp(
            core,
            '/me',
            me: me(name: name, language: language, owner: false),
          );
          expect(byId('section.email-waiting'), findsOneWidget);
          // Everything that opens, and the notes of empty forms.
          for (final id in ['token.tools', 'token.create', 'password.save', 'email.send', 'delete-account']) {
            await core.tester.tap(byId('button.$id'));
            await core.wait();
          }
          expect(byId('toggle.token.tool.get_now'), findsOneWidget);
          for (final id in ['row.token.id-$name', 'row.device.there']) {
            expect(byId(id), findsOneWidget);
          }
          for (final id in _parts) {
            expectWordsApart(core.tester, within: byId('section.$id'));
          }
          final foot = core.tester.getRect(byId('button.me.sign-out'));
          expect(foot.right, lessThanOrEqualTo(size.width - 16));
        }, size: Size(size.width, 8000));
      }
    }
  }
}
