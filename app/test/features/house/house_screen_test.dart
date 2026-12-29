import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../agents_entries.dart' as agents;
import '../frame_entries.dart';
import '../support.dart';
import 'members_entries.dart' as members;

const _parts = ['members', 'household'];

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
  };
  for (final MapEntry(key: request, value: answer) in lists.entries) {
    core.server.handlers[request] = (_) => json(200, answer);
  }
}

void main() {
  setUpAll(loadFonts);

  screenTest('House shows who lives here and the household, and nothing that is the member\'s alone', (core) async {
    await openApp(core, '/house', me: me());
    expect(panels(core.tester), ['Members', 'Household']);
    expect(find.text('01'), findsOneWidget);
    expect(find.text('02'), findsOneWidget);
    expect(find.text('03'), findsNothing);
    for (final id in ['language', 'time-format', 'agents', 'devices', 'notifications']) {
      expect(byId('section.$id'), findsNothing);
    }
    expect(byId('button.house.sign-out'), findsNothing);
  }, size: phone);

  for (final screen in ['things', 'me']) {
    screenTest('the line under the title leads to /$screen', (core) async {
      final router = await openApp(core, '/house', me: me());
      final link = byId('link.house.$screen');
      expect(core.tester.getSemantics(link).linkUrl, Uri.parse('/$screen'));
      await core.tester.tap(link);
      await core.wait();
      expect(addressOf(router), '/$screen');
    });
  }

  for (final panel in ['language', 'time-format', 'agents', 'devices', 'notifications']) {
    screenTest('the old address of the panel $panel leads to Me', (core) async {
      final router = await openApp(core, '/house#$panel', me: me());
      expect(addressOf(router), '/me#$panel');
      expect(byId('section.profile'), findsOneWidget);
    }, size: phone);
  }

  screenTest('another part of the address stays on House', (core) async {
    final router = await openApp(core, '/house#members', me: me());
    expect(addressOf(router), '/house#members');
  });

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
          for (final id in ['time-zone.change', 'agents.tools']) {
            await core.tester.tap(byId('button.$id'));
            await core.wait();
          }
          expect(byId('toggle.agents.tool.get_now'), findsOneWidget);
          expect(byId('select.time-zone'), findsOneWidget);
          expect(byId('row.invite.kim'), findsOneWidget);
          for (final id in _parts) {
            expectWordsApart(core.tester, within: byId('section.$id'));
          }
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
