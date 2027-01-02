import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import 'agents_entries.dart' as sent;
import 'demo.dart';
import 'frame_entries.dart';
import 'house/members_entries.dart' show listed, noor, sam;
import 'me/form_steps.dart';
import 'support.dart';
import 'two_step_entries.dart' show twoStep;

const _twoStep = 'GET /api/v1/me/two-step';
const _connections = 'GET /api/v1/agent-connections';
const _emailChange = 'GET /api/v1/me/email-change';
const _tokens = 'GET /api/v1/agent-tokens';
const _words = 'This needs a newer version of the server. The person who runs it can upgrade it.';

/// The notes on Me for a server before 0.0.9, as in [_notes].
const _firstNotes = {'profile': 'field.profile.name', 'email': 'field.email.new', 'password': 'field.password.current'};

/// The notes on Me for a server before 0.0.10, by the name of what is missing, with something that stands in the same
/// place on a newer server.
const _notes = {
  'two-step': 'button.two-step.on',
  'connect': 'field.agents.address',
  'connections': 'row.connection.id-Claude',
  'delete-account': 'button.delete-account',
};

Finder _note(String what) => byId('note.server-too-old.$what');

void main() {
  setUpAll(loadFonts);

  /// A server of this [version]. It answers as a new one, so that a request which an old one refuses is counted.
  void serve(Core core, String version) => core.server.handlers.addAll({
    health: (_) => json(200, healthOf(null, version: version)),
    _twoStep: (_) => json(200, twoStep()),
    _connections: (_) => json(200, [sent.connection('Claude')]),
    _emailChange: (_) => json(200, <String, Object?>{}),
    _tokens: (_) => json(200, <Object?>[]),
    'GET /api/v1/agent-settings': (_) => json(200, sent.limits()),
    'GET /api/v1/members': (_) => json(200, [sam, noor, listed('kim', 'Kim', twoStep: true)]),
    'GET /api/v1/invites': (_) => json(200, <Object?>[]),
  });

  void expectOld(Core core, [Map<String, String> notes = _notes]) {
    for (final MapEntry(key: what, value: control) in notes.entries) {
      expect(
        find.descendant(of: _note(what), matching: find.text(_words)),
        findsOneWidget,
        reason: what,
      );
      expect(byId(control), findsNothing, reason: control);
    }
    expect(byId('button.agents.setup.copy'), findsNothing);
  }

  void expectNew(Core core) {
    expect(find.text(_words), findsNothing);
    for (final control in [..._firstNotes.values, ..._notes.values]) {
      expect(byId(control), findsOneWidget, reason: control);
    }
    expect(byId('button.agents.setup.copy'), findsOneWidget);
  }

  for (final size in [phone, computer]) {
    screenTest('each part of Me that an older server lacks says so and asks nothing, at ${size.width}', size: size, (
      core,
    ) async {
      serve(core, '0.0.9');
      await openApp(core, '/me', me: me(owner: false));
      expectOld(core);
      // What makes a screen read again asks nothing either.
      for (final event in ['me.updated', 'agent_tokens.changed']) {
        core.socket.say(event, {if (event == 'me.updated') 'me': me(owner: false)});
      }
      await core.wait();
      expect(core.server.requests, isNot(anyOf(contains(_twoStep), contains(_connections))));
      expectWordsApart(core.tester);
    });
  }

  for (final version in ['0.0.7', 'v0.0.8']) {
    for (final size in [phone, computer]) {
      screenTest(
        'a server of version $version also lacks the profile, email and password, at ${size.width}',
        size: size,
        (core) async {
          serve(core, version);
          await openApp(core, '/me', me: me(owner: false));
          expectOld(core, {..._firstNotes, ..._notes});
          expect(byId('button.profile.save'), findsNothing);
          expect(byId('button.email.send'), findsNothing);
          expect(byId('button.password.save'), findsNothing);
          // The address itself is known from the member.
          expect(
            find.descendant(of: byId('section.email'), matching: find.textContaining('You sign in with')),
            findsOneWidget,
          );
          for (final event in ['me.updated', 'email_change.changed']) {
            core.socket.say(event, {if (event == 'me.updated') 'me': me(owner: false, version: 2)});
          }
          await core.wait();
          expect(core.server.requests, isNot(contains(_emailChange)));
          expectWordsApart(core.tester);
        },
      );
    }
  }

  screenTest('a server of version 0.0.9 has the profile, email and password', (core) async {
    serve(core, '0.0.9');
    await openApp(core, '/me', me: me(owner: false));
    for (final MapEntry(key: what, value: control) in _firstNotes.entries) {
      expect(_note(what), findsNothing, reason: what);
      expect(byId(control), findsOneWidget, reason: control);
    }
    expect(core.server.count(_emailChange), greaterThan(0));
  });

  screenTest('the owner reads it too, and not that they must hand the household over first', (core) async {
    serve(core, '0.0.9');
    await openApp(core, '/me', me: me());
    expectOld(core);
    expect(byId('link.delete-account.house'), findsNothing);
  });

  screenTest('an access token can still be made, and only the link to the page about it is missing', (core) async {
    core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('homeganizr/secret'),
      (_) async => null,
    );
    serve(core, 'v0.0.9');
    core.server.handlers['POST /api/v1/agent-tokens'] = (_) =>
        json(201, {'token': sent.token('Pantry'), 'secret': 'not a real one'});
    await openApp(core, '/me', me: me());
    expect(core.server.count(_tokens), greaterThan(0));
    await typeIn(core, 'token.name', 'Pantry');
    await typeIn(core, 'token.password', 'correct horse');
    await press(core, 'button.token.create');
    expect(typedIn(core, 'token.secret'), 'not a real one');
    expect(typedIn(core, 'token.address'), '$homeOrigin/mcp');
    expect(_note('token.setup'), findsOneWidget);
    expect(byId('button.token.setup.copy'), findsNothing);
    // It is a note in its place: a screen reader is not interrupted by it.
    expect(core.tester.getSemantics(_note('token.setup')), isSemantics(isLiveRegion: false));
  });

  screenTest('"Make owner" is hidden, and the other keys of the members stay', (core) async {
    serve(core, '0.0.9');
    await openApp(core, '/house', me: me());
    expect(byId('button.member.remove.noor'), findsOneWidget);
    expect(byId('button.member.make-owner.noor'), findsNothing);
    serve(core, '0.0.10');
    core.socket.hello('0.0.10');
    await core.wait();
    expect(byId('button.member.make-owner.noor'), findsOneWidget);
  });

  for (final version in ['0.0.10', 'v0.0.10', '0.1.0', 'dev', '0.0.9-rc.1', 'v0.0.9-3-gabc1234']) {
    screenTest('a server of version $version has everything', (core) async {
      serve(core, version);
      await openApp(core, '/me', me: me(owner: false));
      expectNew(core);
      expect(core.server.count(_twoStep), greaterThan(0));
      expect(core.server.count(_connections), greaterThan(0));
    });
  }

  screenTest('everything shows until the server has answered, and an older one then changes it', (core) async {
    serve(core, '0.0.9');
    final late = Held();
    core.server.handlers[health] = late.call;
    await openApp(core, '/me', me: me(owner: false));
    expectNew(core);
    final asked = core.server.count(_twoStep);
    late.answer(json(200, healthOf(null, version: '0.0.9')));
    await core.wait();
    expectOld(core);
    core.socket.say('me.updated', {'me': me(owner: false, version: 2)});
    await core.wait();
    expect(core.server.count(_twoStep), asked);
  });

  screenTest('a server that does not answer the question has everything', (core) async {
    serve(core, '0.0.9');
    core.server.handlers[health] = (_) => json(503, null);
    await openApp(core, '/me', me: me(owner: false));
    expectNew(core);
  });

  screenTest('the notes go when the server is upgraded, without a restart', (core) async {
    serve(core, '0.0.8');
    await openApp(core, '/me', me: me(owner: false));
    expectOld(core, {..._firstNotes, ..._notes});
    serve(core, '0.0.10');
    core.socket.drop();
    await core.wait(const Duration(seconds: 1));
    core.socket.hello('0.0.10');
    // The question to the server, then those of the panels.
    await core.wait();
    await core.wait();
    expectNew(core);
    expect(core.server.count(_emailChange), 1);
    expect(core.server.count(_twoStep), 1);
    expect(core.server.count(_connections), 1);
  });

  for (final language in ['en', 'fr', 'es']) {
    for (final width in [320.0, 1280.0]) {
      screenTest('the notes stand apart at $width in $language', size: Size(width, 6000), (core) async {
        serve(core, '0.0.8');
        await openApp(core, '/me', me: me(language: language));
        for (final what in [..._firstNotes.keys, ..._notes.keys]) {
          expect(_note(what), findsOneWidget, reason: what);
        }
        expectWordsApart(core.tester, within: find.byType(PageScroll));
      });
    }
  }
}
