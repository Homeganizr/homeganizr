import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../agents_entries.dart' as sent;
import '../support.dart';

const _limits = 'GET /api/v1/agent-settings';
const _tokens = 'GET /api/v1/agent-tokens';

void main() {
  setUpAll(loadFonts);

  Finder textIn(String row, Pattern text) =>
      find.descendant(of: byId('row.token.id-$row'), matching: find.textContaining(text));
  String fieldText(WidgetTester tester, String id) => tester
      .widget<EditableText>(find.descendant(of: byId('field.$id'), matching: find.byType(EditableText)))
      .controller
      .text;

  Future<void> open(Core core, {List<Object?> tokens = const [], Map<String, Object?>? limits}) async {
    core.server.handlers[_limits] = (_) => json(200, limits ?? sent.limits());
    core.server.handlers[_tokens] = (_) => json(200, tokens);
    await openApp(core, '/me', me: member());
  }

  Future<void> press(Core core, String id) async {
    await core.tester.ensureVisible(byId(id));
    await core.wait();
    await core.tester.tap(byId(id));
    await core.wait();
  }

  screenTest('access off: the panel says so in a plain line', (core) async {
    await open(core, limits: sent.limits(enabled: false));
    const line = 'Agents cannot use the household right';
    expect(find.descendant(of: byId('section.agents'), matching: find.textContaining(line)), findsOneWidget);
  });

  group('the tokens', () {
    for (final size in [phone, computer]) {
      screenTest('a row says what the token is, and only one that works has "Revoke", at ${size.width}', size: size, (
        core,
      ) async {
        await open(
          core,
          tokens: [
            sent.token('Kitchen', lastUsed: '2030-12-05'),
            sent.token('Script', state: 'revoked', revoked: '2030-11-20', tools: 1),
            sent.token('Spring', state: 'expired', expires: '2030-11-25', access: 'read', tools: 2),
          ],
        );
        for (final (row, line) in [
          ('Kitchen', 'Read and write · 7 tools'),
          ('Kitchen', 'Good until Sat 1 Mar'),
          ('Kitchen', 'Last used Thu 5 Dec'),
          ('Script', 'Read and write · 1 tool'),
          ('Script', 'Revoked on Wed 20 Nov'),
          ('Script', 'Not used yet'),
          ('Script', 'REVOKED'),
          ('Spring', 'Read-only · 2 tools'),
          ('Spring', 'Ran out on Mon 25 Nov'),
          ('Spring', 'EXPIRED'),
        ]) {
          expect(textIn(row, line), findsOneWidget, reason: '$row: $line');
        }
        expect(core.tester.getSemantics(byId('button.token.revoke.id-Kitchen')), isSemantics(label: 'Revoke Kitchen'));
        expect(byId('button.token.revoke.id-Script'), findsNothing);
        expect(byId('button.token.revoke.id-Spring'), findsNothing);
        await press(core, 'button.token.tools');
        expectWordsApart(core.tester, within: byId('section.agents'));
        final tops = [
          for (final row in ['Kitchen', 'Script', 'Spring']) core.tester.getTopLeft(byId('row.token.id-$row')).dy,
        ];
        expect(tops, [...tops]..sort());
      });
    }

    screenTest('no tokens yet: a plain line', (core) async {
      await open(core);
      expect(find.text('You have no tokens yet. Make one below to give an agent access.'), findsOneWidget);
    });

    screenTest('a token that ran out while the window was away shows it when the window comes back', (core) async {
      await open(core, tokens: [sent.token('Kitchen')]);
      core.server.handlers[_tokens] = (_) => json(200, [sent.token('Kitchen', state: 'expired')]);
      core.tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await core.wait();
      expect(textIn('Kitchen', 'EXPIRED'), findsOneWidget);
    });

    screenTest('it follows the live event', (core) async {
      await open(core);
      core.server.handlers[_tokens] = (_) => json(200, [sent.token('Kitchen')]);
      core.socket.say('agent_tokens.changed');
      await core.wait();
      expect(byId('row.token.id-Kitchen'), findsOneWidget);
    });

    screenTest('a first read that failed says so, and "Try again" brings the list', (core) async {
      core.server.handlers[_tokens] = (_) => refusal(403, 'no');
      await openApp(core, '/me', me: member());
      expect(find.text('Your tokens could not be loaded.'), findsOneWidget);
      core.server.handlers[_tokens] = (_) => json(200, [sent.token('Kitchen')]);
      await press(core, 'button.agent-tokens.retry');
      expect(byId('row.token.id-Kitchen'), findsOneWidget);
    });
  });

  group('the form for a new token', () {
    Matcher on({required bool value, bool enabled = true, String? hint}) =>
        isSemantics(isToggled: value, isEnabled: enabled, hint: hint);

    screenTest('it starts with Read-only, 90 days and every tool that reads', (core) async {
      await open(core);
      expect(core.tester.getSemantics(byId('choice.token.access.read')), isSemantics(isChecked: true));
      expect(core.tester.getSemantics(byId('choice.token.days.days90')), isSemantics(isChecked: true));
      expect(find.text('3 tools chosen'), findsOneWidget);
      final name = core.tester.getTopLeft(byId('field.token.name')).dy;
      final password = core.tester.getTopLeft(byId('field.token.password')).dy;
      expect(password, greaterThan(name));
      expect(core.tester.getTopLeft(byId('button.token.create')).dy, greaterThan(password));
    });

    screenTest('a tool that the access or the household does not allow is locked, with the reason', (core) async {
      await open(core, limits: sent.limits(off: ['delete_task']));
      await press(core, 'button.token.tools');
      Finder tool(String name) => byId('toggle.token.tool.$name');
      expect(core.tester.getSemantics(tool('get_now')), on(value: true));
      expect(
        core.tester.getSemantics(tool('complete_occurrence')),
        on(value: false, enabled: false, hint: 'Needs read and write'),
      );
      expect(
        core.tester.getSemantics(tool('delete_task')),
        on(value: false, enabled: false, hint: 'Switched off by the owner'),
      );

      await press(core, 'choice.token.access.read_write');
      expect(core.tester.getSemantics(tool('complete_occurrence')), on(value: true));
      expect(core.tester.getSemantics(tool('delete_task')), on(value: false, enabled: false));
      expect(find.text('6 tools chosen'), findsOneWidget);

      await press(core, 'toggle.token.tool.get_now');
      expect(core.tester.getSemantics(tool('get_now')), on(value: false));
      expect(find.text('5 tools chosen'), findsOneWidget);
    });

    screenTest('the tools follow a live change of the limits, and what is typed stays', (core) async {
      await open(core);
      await core.tester.enterText(byId('field.token.name'), 'Half written');
      // The page scrolls to the field first.
      await core.wait(const Duration(seconds: 1));
      await press(core, 'choice.token.access.read_write');
      expect(find.text('7 tools chosen'), findsOneWidget);
      core.server.handlers[_limits] = (_) => json(200, sent.limits(version: 2, off: ['delete_place', 'get_now']));
      core.server.handlers[_tokens] = (_) => json(200, [sent.token('Kitchen')]);
      core.socket
        ..say('agent_settings.changed')
        ..say('agent_tokens.changed');
      await core.wait();
      expect(find.text('5 tools chosen'), findsOneWidget);
      expect(byId('row.token.id-Kitchen'), findsOneWidget);
      expect(fieldText(core.tester, 'token.name'), 'Half written');
    });

    screenTest('another member, signed in from another tab, finds the form empty', (core) async {
      await open(core);
      await core.tester.enterText(byId('field.token.name'), 'Half written');
      await core.tester.enterText(byId('field.token.password'), 'correct horse');
      await core.wait();
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'vera'));
      await core.done(core.session.refresh());
      await core.wait();
      expect(fieldText(core.tester, 'token.name'), isEmpty);
      expect(fieldText(core.tester, 'token.password'), isEmpty);
    });
  });
}
