import 'dart:ui';

import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'frame_entries.dart';

void main() {
  setUpAll(loadFonts);

  bool isLit(Core core, String id) =>
      core.tester.getSemantics(byId(id)).flagsCollection.isChecked == CheckedState.isTrue;

  screenTest('the language and the time format in effect are lit, and follow another window', (core) async {
    await openApp(core, '/house', me: me());
    expect(isLit(core, 'choice.language.en'), isTrue);
    expect(isLit(core, 'choice.time-format.h12'), isTrue);
    expect(find.text('8:00 PM'), findsOneWidget);
    expect(find.text('20:00'), findsOneWidget);

    core.socket.say('me.updated', {'me': me(version: 2, language: 'fr', timeFormat: 'h24')});
    await core.wait();
    expect(isLit(core, 'choice.language.fr'), isTrue);
    expect(isLit(core, 'choice.time-format.h24'), isTrue);
    expect(find.text('Langue'), findsOneWidget);
  });

  const patch = 'PATCH /api/v1/me';
  Future<void> press(Core core, String id, {int times = 1}) async {
    await core.tester.ensureVisible(byId(id));
    await core.tester.pump();
    for (var i = 0; i < times; i++) {
      await core.tester.tap(byId(id));
    }
    await core.wait();
  }

  screenTest('a language shows at once and is sent once; a refusal puts the old one back without a word', (core) async {
    final held = Held();
    core.server.handlers[patch] = held.call;
    await openApp(core, '/house', me: me());
    await press(core, 'choice.language.fr', times: 2);
    expect(isLit(core, 'choice.language.fr'), isTrue);
    expect(find.text('Langue'), findsOneWidget);
    expect(core.server.count(patch), 1);
    expect(bodyOf(core.server.sent.lastWhere((request) => request.method == 'PATCH')), {'language': 'fr'});
    held.answer(refusal(429, 'too_many_requests'));
    await core.wait();
    expect(isLit(core, 'choice.language.en'), isTrue);
    expect(find.text('Server words.'), findsNothing);
  });

  screenTest('the answer to an earlier choice does not take the place of the latest', (core) async {
    final held = Held();
    core.server.handlers[patch] = held.call;
    await openApp(core, '/house', me: me());
    await press(core, 'choice.language.fr');
    await press(core, 'choice.language.es');
    held.answer(json(200, me(version: 2, language: 'fr', timeFormat: 'h24')));
    await core.wait();
    expect(isLit(core, 'choice.language.es'), isTrue);
    held.answer(json(200, me(version: 3, language: 'es', timeFormat: 'h24')));
    await core.wait();
    expect(isLit(core, 'choice.language.es'), isTrue);
  });

  screenTest('a choice that waits for its save wins over an older copy of the member, also after a reload', (
    core,
  ) async {
    core.server.handlers[patch] = Held().call;
    await openApp(core, '/house', me: me());
    await press(core, 'choice.language.fr');
    core.socket.say('me.updated', {'me': me(version: 2)});
    await core.wait();
    expect(isLit(core, 'choice.language.fr'), isTrue);

    // The page is loaded again before the save has arrived.
    final again = Core(core.tester, stored: core.storage.values);
    addTearDown(again.container.dispose);
    await core.tester.pumpWidget(const SizedBox());
    again.server.handlers[patch] = Held().call;
    await openApp(again, '/house', me: me(version: 2));
    expect(isLit(again, 'choice.language.fr'), isTrue);
    expect(find.text('Langue'), findsOneWidget);
    expect(again.server.count(patch), 1);
    expect(bodyOf(again.server.sent.lastWhere((request) => request.method == 'PATCH')), {'language': 'fr'});
  });

  screenTest('the lit time format can be chosen, and is then a choice of the member', (core) async {
    core.server.handlers[patch] = (_) => json(200, me(version: 2, chosenTimeFormat: 'h12'));
    await openApp(core, '/house', me: me());
    await press(core, 'choice.time-format.h12');
    expect(bodyOf(core.server.sent.lastWhere((request) => request.method == 'PATCH')), {'time_format': 'h12'});
    await press(core, 'choice.time-format.h12');
    expect(core.server.count(patch), 1);
  });

  screenTest('a save of the time format and its refusal are still there after leaving House', (core) async {
    final held = Held();
    core.server.handlers[patch] = held.call;
    final router = await openApp(core, '/house', me: me());
    await press(core, 'choice.time-format.h24', times: 2);
    router.go('/things');
    await core.wait();
    router.go('/house');
    await core.wait();
    expect(core.tester.getSemantics(byId('choice.time-format.h24')).flagsCollection.isEnabled, Tristate.isFalse);
    await press(core, 'choice.time-format.h24');
    expect(core.server.count(patch), 1);

    router.go('/things');
    await core.wait();
    held.answer(refusal(422, 'invalid_time_format'));
    await core.wait();
    router.go('/house');
    await core.wait();
    expect(find.descendant(of: byId('note.time-format'), matching: find.text('Server words.')), findsOneWidget);
    expect(isLit(core, 'choice.time-format.h12'), isTrue);
  });

  screenTest('the refusal of a time format does not reach the next session', (core) async {
    final held = Held();
    core.server.handlers[patch] = held.call;
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'noor'));
    final router = await openApp(core, '/house', me: me());
    await press(core, 'choice.time-format.h24');
    await core.done(core.session.signOut());
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    router.go('/house');
    await core.wait();
    held.answer(refusal(422, 'invalid_time_format'));
    await core.wait();
    expect(find.text('Server words.'), findsNothing);
    expect(core.tester.getSemantics(byId('choice.time-format.h24')).flagsCollection.isEnabled, Tristate.isTrue);
  });
}
