import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/before_sign_out.dart';
import 'package:homeganizr/core/session/not_saved.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';
import 'agents_entries.dart' as agents;
import 'frame_entries.dart';
import 'members_entries.dart' as members;

const _parts = ['members', 'household', 'language', 'time-format', 'agents', 'devices'];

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
    'GET /api/v1/members': [members.listed('sam', name, owner: true), members.listed('noor', name)],
    'GET /api/v1/invites': [members.invite('kim', name, deliveryFailed: true)],
    'GET /api/v1/agent-settings': agents.limits(off: ['delete_task']),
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

  screenTest('House shows its six panels in order, and who is signed in at the foot', (core) async {
    await openApp(core, '/house', me: me());
    expect(panels(core.tester), ['Members', 'Household', 'Language', 'Time format', 'Agents', 'Devices']);
    for (final number in ['01', '02', '03', '04', '05', '06']) {
      expect(find.text(number), findsOneWidget);
    }
    expect(find.textContaining('Signed in as Sam', findRichText: true), findsOneWidget);
  }, size: phone);

  screenTest('the line under the title leads to Things', (core) async {
    final router = await openApp(core, '/house', me: me());
    final link = byId('link.house.things');
    expect(core.tester.getSemantics(link).linkUrl, Uri.parse('/things'));
    await core.tester.tap(link);
    await core.wait();
    expect(addressOf(router), '/things');
  });

  screenTest('two presses on Sign out send one request, and the key is busy meanwhile', (core) async {
    final held = Held();
    core.server.handlers['DELETE /api/v1/session'] = held.call;
    await openApp(core, '/house', me: me());
    final key = byId('button.house.sign-out');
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
    await openApp(core, '/house', me: me());
    final job = _Job();
    core.container.read(signOutJobsProvider).add(job);
    await core.tester.ensureVisible(byId('button.house.sign-out'));
    await core.tester.pump();
    await core.tester.tap(byId('button.house.sign-out'));
    await core.wait();
    expect(core.server.count('DELETE /api/v1/session'), 0);
    job.answer();
    await core.wait();
    expect(core.server.count('DELETE /api/v1/session'), 1);
  }, size: phone);

  for (final size in [phone, computer]) {
    for (final language in ['en', 'fr', 'es']) {
      for (final name in ['Maximiliana Wolfeschlegelsteinhausen', 'M' * 60]) {
        screenTest('nothing overflows at ${size.width}px in $language for ${name.substring(0, 5)}', (core) async {
          // An overflow is an exception, which fails the test by itself.
          _fill(core, name);
          await openApp(
            core,
            '/house',
            me: me(name: name, language: language, timeZone: 'America/Argentina/ComodRivadavia'),
          );
          // Everything that opens, and the note of an empty form for a token.
          for (final id in ['time-zone.change', 'agents.tools', 'token.tools', 'token.create']) {
            await core.tester.tap(byId('button.$id'));
            await core.wait();
          }
          expect(byId('toggle.token.tool.get_now'), findsOneWidget);
          expect(byId('toggle.agents.tool.get_now'), findsOneWidget);
          expect(byId('select.time-zone'), findsOneWidget);
          for (final id in ['row.invite.kim', 'row.token.id-$name', 'row.device.there']) {
            expect(byId(id), findsOneWidget);
          }
          for (final id in _parts) {
            expectWordsApart(core.tester, within: byId('section.$id'));
          }
          final foot = core.tester.getRect(byId('button.house.sign-out'));
          expect(foot.right, lessThanOrEqualTo(size.width - 16));
          await core.tester.tap(byId('button.member.remove.noor'));
          await core.wait();
          final dialog = find.byType(ArcadeDialog);
          expectWordsApart(core.tester, within: dialog);
          expect(core.tester.getRect(dialog).right, lessThanOrEqualTo(size.width));
        }, size: Size(size.width, 6000));
      }
    }
  }
}
