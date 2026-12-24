import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';
import 'agents_entries.dart' as sent;

const _tokens = 'GET /api/v1/agent-tokens';
const _delete = 'DELETE /api/v1/agent-tokens/id-Kitchen';

void main() {
  setUpAll(loadFonts);

  late final dialog = byId('dialog.token.revoke');
  Finder key(String name) => byId('button.token.revoke.id-$name');
  void expectFocus(Core core, Finder what) => expect(core.tester.getSemantics(what), isSemantics(isFocused: true));

  void serve(Core core, {String kitchen = 'active', bool study = true}) =>
      core.server.handlers[_tokens] = (_) =>
          json(200, [sent.token('Kitchen', state: kitchen), if (study) sent.token('Study')]);

  Future<void> open(Core core, {bool study = true}) async {
    core.server.handlers['GET /api/v1/agent-settings'] = (_) => json(200, sent.limits());
    serve(core, study: study);
    await openApp(core, '/house', me: member());
  }

  Future<void> ask(Core core) async {
    await core.tester.ensureVisible(key('Kitchen'));
    await core.wait();
    await core.tester.tap(key('Kitchen'));
    await core.wait();
  }

  Future<void> confirm(Core core) async {
    await core.tester.tap(byId('button.token.revoke.confirm'));
    await core.wait();
  }

  screenTest('it asks in a dialog that names the token; "Keep token" sends nothing', (core) async {
    await open(core);
    await ask(core);
    expect(find.text('Revoke Kitchen?'), findsOneWidget);
    expectFocus(core, byId('button.token.revoke.keep'));
    await core.tester.tap(byId('button.token.revoke.keep'));
    await core.wait();
    expect(dialog, findsNothing);
    expectFocus(core, key('Kitchen'));
    expect(core.server.requests.where((request) => request.startsWith('DELETE')), isEmpty);
  });

  screenTest('another member takes over while a revoke is on its way: the dialog about the token goes', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await ask(core);
    await confirm(core);
    expect(dialog, findsOneWidget);
    core.server.handlers[_tokens] = (_) => json(200, const <Object?>[]);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'noor'));
    await core.done(core.session.refresh());
    await core.wait();
    expect(dialog, findsNothing);
    expect(key('Kitchen'), findsNothing);
    held.answer(refusal(409, 'late'));
    await core.wait();
    expect(dialog, findsNothing);
    expect(find.text('Server words.'), findsNothing);
    expect(saidIn(core.tester), isEmpty);
  });

  screenTest('a removal with the keyboard does not move the page to its top', size: phone, (core) async {
    await open(core);
    core.server.handlers[_delete] = (_) {
      serve(core, kitchen: 'revoked');
      return noContent();
    };
    double offset() => core.tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    final node = Focus.of(core.tester.element(find.descendant(of: key('Kitchen'), matching: find.byType(ArcadeText))));
    await core.tester.ensureVisible(key('Kitchen'));
    node.requestFocus();
    await core.wait();
    final before = offset();
    expect(before, greaterThan(300));
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    await tab(core.tester);
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    await core.wait();
    expect(dialog, findsNothing);
    expectFocus(core, key('Study'));
    expect((offset() - before).abs(), lessThan(300));
  });

  screenTest('two presses revoke once; it is said, and the focus goes to the next key', (core) async {
    await open(core);
    final held = Held();
    core.server.handlers[_delete] = held.call;
    await ask(core);
    await core.tester.tap(byId('button.token.revoke.confirm'));
    await confirm(core);
    expect(core.server.count(_delete), 1);
    expect(dialog, findsOneWidget);
    serve(core, kitchen: 'revoked');
    held.answer(noContent());
    await core.wait(const Duration(milliseconds: 100));
    expect(dialog, findsNothing);
    expect(key('Kitchen'), findsNothing);
    expect(saidIn(core.tester), ['Kitchen revoked.']);
    expectFocus(core, key('Study'));
  });

  screenTest('a token that has gone already counts as revoked', (core) async {
    await open(core);
    core.server.handlers[_delete] = (_) => refusal(404, 'agent_token_not_found');
    await ask(core);
    await confirm(core);
    expect(dialog, findsNothing);
    expect(find.text('Server words.'), findsNothing);
  });

  screenTest('a refusal stays in the dialog', (core) async {
    await open(core);
    core.server.handlers[_delete] = (_) => refusal(429, 'too_many_requests');
    await ask(core);
    await confirm(core);
    expect(find.descendant(of: dialog, matching: find.text('Server words.')), findsOneWidget);
  });

  screenTest('revoked in another window: the dialog closes and the focus goes on', (core) async {
    await open(core);
    await ask(core);
    serve(core, kitchen: 'revoked');
    core.socket.say('agent_tokens.changed');
    await core.wait();
    expect(dialog, findsNothing);
    expectFocus(core, key('Study'));
  });

  screenTest('the last key has gone: the part keeps the focus', (core) async {
    await open(core, study: false);
    await ask(core);
    await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await core.wait();
    expectFocus(core, key('Kitchen'));
    serve(core, kitchen: 'revoked', study: false);
    core.socket.say('agent_tokens.changed');
    await core.wait();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'your tokens');
  });

  screenTest('nothing pulls the focus away from a field', (core) async {
    await open(core);
    await ask(core);
    await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await core.wait();
    await core.tester.showKeyboard(byId('field.token.name'));
    await core.wait();
    serve(core, kitchen: 'revoked');
    core.socket.say('agent_tokens.changed');
    await core.wait();
    expect(key('Kitchen'), findsNothing);
    expectFocus(core, byId('field.token.name'));
  });
}
