import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../agents_entries.dart' as sent;
import '../demo.dart';
import '../support.dart';

const _list = 'GET /api/v1/agent-connections';
const _delete = 'DELETE /api/v1/agent-connections/id-Claude';

void main() {
  setUpAll(loadFonts);

  late final dialog = byId('dialog.connection.end');
  Finder key(String name) => byId('button.connection.end.id-$name');
  Finder textIn(String row, Pattern text) =>
      find.descendant(of: byId('row.connection.id-$row'), matching: find.textContaining(text));
  void expectFocus(Core core, Finder what) => expect(core.tester.getSemantics(what), isSemantics(isFocused: true));

  void serve(Core core, List<Object?> connections) => core.server.handlers[_list] = (_) => json(200, connections);

  final two = [sent.connection('Claude', site: 'claude.ai', lastUsed: '2030-12-05'), sent.connection('Helper')];

  Future<void> open(Core core, {List<Object?>? connections, String? demo}) async {
    core.server.handlers['GET /api/v1/agent-settings'] = (_) => json(200, sent.limits());
    core.server.handlers['GET /api/v1/agent-tokens'] = (_) => json(200, const <Object?>[]);
    serve(core, connections ?? two);
    onDemo(core, demo);
    await openApp(core, '/me', me: member());
    await core.wait();
  }

  Future<void> press(Core core, Finder what) async {
    await core.tester.ensureVisible(what);
    await core.wait();
    await core.tester.tap(what);
    await core.wait();
  }

  Future<void> confirm(Core core) async {
    await core.tester.tap(byId('button.connection.end.confirm'));
    await core.wait();
  }

  for (final size in [phone, computer]) {
    screenTest('a row says who it is, what it may do and when, at ${size.width}', size: size, (core) async {
      await open(
        core,
        connections: [
          ...two,
          sent.connection('Reader', site: 'reader.example', access: 'read'),
        ],
      );
      for (final (row, line) in [
        ('Claude', 'From claude.ai'),
        ('Claude', 'Read and write'),
        ('Claude', 'Connected Sun 1 Dec'),
        ('Claude', 'Last used Thu 5 Dec'),
        ('Helper', 'Homeganizr could not check who made it.'),
        ('Helper', 'Not used yet'),
        ('Reader', 'Read-only'),
      ]) {
        expect(textIn(row, line), findsOneWidget, reason: '$row: $line');
      }
      expect(textIn('Claude', 'could not check'), findsNothing);
      expect(core.tester.getSemantics(key('Claude')), isSemantics(label: 'End access for Claude'));
      await core.tester.ensureVisible(key('Reader'));
      await core.wait();
      expectWordsApart(core.tester, within: byId('section.agent-connections'));
      expect(
        core.tester.getTopLeft(byId('section.agent-connections')).dy,
        lessThan(core.tester.getTopLeft(byId('section.agent-tokens')).dy),
      );
    });
  }

  screenTest('a name with marks of a text format is shown as it is written', (core) async {
    const name = '<b>**Claude**</b> {{site}}';
    await open(core, connections: [sent.connection(name)]);
    expect(textIn(name, name), findsWidgets);
  });

  screenTest('nothing connected: a plain line', (core) async {
    await open(core, connections: const []);
    expect(find.text('No assistant is connected.'), findsOneWidget);
  });

  screenTest('the address is shown and "Copy" puts it on the clipboard', (core) async {
    final copied = <String>[];
    core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      }
      return null;
    });
    await open(core);
    expect(find.textContaining('Give this address to your assistant.'), findsOneWidget);
    expect(find.text('For an assistant that asks for a token, make one here.'), findsOneWidget);
    expect(core.tester.getSemantics(byId('button.agents.address.copy')), isSemantics(label: 'Copy address'));
    await press(core, byId('button.agents.address.copy'));
    expect(copied, [endsWith('/mcp')]);
    expect(find.text('Copied'), findsOneWidget);
  });

  screenTest('a public demo invites nobody to connect', (core) async {
    await open(core, connections: const [], demo: 'public');
    expect(byId('note.demo.connect'), findsOneWidget);
    expect(byId('field.agents.address'), findsNothing);
    expect(byId('button.agents.address.copy'), findsNothing);
    expect(byId('button.agents.setup.copy'), findsNothing);
    expect(find.textContaining('Give this address'), findsNothing);
  });

  screenTest('it follows the live event', (core) async {
    await open(core, connections: const []);
    serve(core, two);
    core.socket.say('agent_tokens.changed');
    await core.wait();
    expect(byId('row.connection.id-Claude'), findsOneWidget);
  });

  screenTest('it asks in a dialog that names the assistant; "Keep access" sends nothing', (core) async {
    await open(core);
    await press(core, key('Claude'));
    expect(find.text('End access for Claude?'), findsOneWidget);
    expect(find.textContaining('has to be approved again'), findsOneWidget);
    expectFocus(core, byId('button.connection.end.keep'));
    await core.tester.tap(byId('button.connection.end.keep'));
    await core.wait();
    expect(dialog, findsNothing);
    expectFocus(core, key('Claude'));
    expect(core.server.requests.where((request) => request.startsWith('DELETE')), isEmpty);
  });

  screenTest('two presses end it once; it is said, and the focus goes to the next key', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await press(core, key('Claude'));
    await core.tester.tap(byId('button.connection.end.confirm'));
    await confirm(core);
    expect(core.server.count(_delete), 1);
    expect(dialog, findsOneWidget);
    serve(core, [sent.connection('Helper')]);
    held.answer(noContent());
    await core.wait(const Duration(milliseconds: 100));
    expect(dialog, findsNothing);
    expect(key('Claude'), findsNothing);
    expect(saidIn(core.tester), ['Access ended for Claude.']);
    expectFocus(core, key('Helper'));
  });

  screenTest('one that has gone already counts as ended', (core) async {
    await open(core);
    core.server.handlers[_delete] = (_) {
      serve(core, [sent.connection('Helper')]);
      return refusal(404, 'agent_connection_not_found');
    };
    await press(core, key('Claude'));
    await confirm(core);
    expect(dialog, findsNothing);
    expect(find.text('Server words.'), findsNothing);
    expect(key('Claude'), findsNothing);
  });

  screenTest('a refusal stays in the dialog', (core) async {
    await open(core);
    core.server.handlers[_delete] = (_) => refusal(429, 'too_many_requests');
    await press(core, key('Claude'));
    await confirm(core);
    expect(find.descendant(of: dialog, matching: find.text('Server words.')), findsOneWidget);
    expect(key('Claude'), findsOneWidget);
  });

  screenTest('ended in another window: the dialog closes and the focus goes on', (core) async {
    await open(core);
    await press(core, key('Claude'));
    serve(core, [sent.connection('Helper')]);
    core.socket.say('agent_tokens.changed');
    await core.wait();
    expect(dialog, findsNothing);
    expectFocus(core, key('Helper'));
  });

  screenTest('the last key has gone: the part keeps the focus', (core) async {
    await open(core, connections: [sent.connection('Claude')]);
    await press(core, key('Claude'));
    serve(core, const []);
    core.socket.say('agent_tokens.changed');
    await core.wait();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'your assistants');
  });

  screenTest('a first read that failed says so, and "Try again" brings the list', (core) async {
    core.server.handlers[_list] = (_) => refusal(403, 'no');
    core.server.handlers['GET /api/v1/agent-settings'] = (_) => json(200, sent.limits());
    core.server.handlers['GET /api/v1/agent-tokens'] = (_) => json(200, const <Object?>[]);
    await openApp(core, '/me', me: member());
    expect(find.text('Your assistants could not be loaded.'), findsOneWidget);
    serve(core, two);
    await press(core, byId('button.agent-connections.retry'));
    expect(byId('row.connection.id-Claude'), findsOneWidget);
  });

  for (final language in ['fr', 'es']) {
    screenTest('nothing is clipped at 320 in $language', size: const Size(320, 700), (core) async {
      core.server.handlers['GET /api/v1/agent-settings'] = (_) => json(200, sent.limits());
      core.server.handlers['GET /api/v1/agent-tokens'] = (_) => json(200, const <Object?>[]);
      serve(core, [
        sent.connection('A' * 60, site: '${'a' * 40}.example.test'),
        sent.connection('An assistant with a long name that goes on', lastUsed: '2030-12-05'),
      ]);
      await openApp(core, '/me', me: {...member(), 'language': language});
      await core.wait();
      await core.tester.ensureVisible(key('A' * 60));
      await core.wait();
      expectWordsApart(core.tester, within: byId('section.agent-connections'));
      await press(core, key('A' * 60));
      expect(dialog, findsOneWidget);
      expect(core.tester.takeException(), isNull);
    });
  }
}
