import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/api/lasting.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/core/session/pending_language.dart';
import 'package:homeganizr/core/session/session.dart';

import '../support.dart';

const _me = 'GET /api/v1/me';
const _save = 'PATCH /api/v1/me';

void main() {
  String language(Core core) => core.container.read(currentLanguageProvider).languageCode;
  String? pending(Core core) => core.storage.values[PendingLanguageStore.key];
  String stored(String member, String language, {int after = 1}) =>
      jsonEncode({'member': member, 'language': language, 'after': after});

  /// Signed in, with a save that the test answers.
  Future<Held> open(Core core) async {
    final held = Held();
    core.server.handlers[_save] = held.call;
    await core.open(me: member());
    return held;
  }

  coreTest('a choice shows at once with its clock, is saved so that it outlives the page, and is then confirmed', (
    core,
  ) async {
    final save = await open(core);
    final choosing = core.session.chooseLanguage('fr');
    expect(core.server.count(_save), 1);
    expect(core.server.sent.last.extra[lastsBeyondPage], isTrue);
    expect(core.server.sent.last.data, '{"language":"fr"}');
    expect(language(core), 'fr');
    expect(core.storage.values[languageKey], 'fr');
    expect(core.state.me!.member.timeFormat, TimeFormat.h24);
    expect(pending(core), stored('sam', 'fr'));
    save.answer(json(200, member(version: 2, language: 'fr', timeFormat: 'h24')));
    await core.done(choosing);
    expect(pending(core), isNull);
    expect(core.state.me!.version, 2);
  });

  coreTest('two presses of the same language send one request', (core) async {
    await open(core);
    core.session
      ..chooseLanguage('fr').ignore()
      ..chooseLanguage('fr').ignore();
    await core.wait();
    expect(core.server.count(_save), 1);
  });

  coreTest('a refusal brings the earlier language back, on the screen and on the device', (core) async {
    final save = await open(core);
    final choosing = core.session.chooseLanguage('fr');
    save.answer(refusal(422, 'invalid_language'));
    await core.done(choosing);
    expect(language(core), 'en');
    expect(core.storage.values[languageKey], 'en');
    expect(core.state.me!.member.language, Language.en);
    expect(pending(core), isNull);
  });

  coreTest('the refusal of an earlier choice does not take the later one back', (core) async {
    final save = await open(core);
    final first = core.session.chooseLanguage('fr');
    final second = core.session.chooseLanguage('es');
    save.answer(refusal(422, 'invalid_language'));
    await core.done(first);
    expect(language(core), 'es');
    save.answer(json(200, member(version: 2, language: 'es')));
    await core.done(second);
    expect((language(core), pending(core)), ('es', null));
  });

  coreTest('back to the language of the account: the answer to the earlier save does not show', (core) async {
    final save = await open(core);
    final first = core.session.chooseLanguage('fr');
    final second = core.session.chooseLanguage('en');
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.done(first);
    expect(language(core), 'en');
    save.answer(json(200, member(version: 3)));
    await core.done(second);
    expect((language(core), pending(core)), ('en', null));
  });

  coreTest('a second choice is sent only when the save on its way is over, so the latest one ends on the account', (
    core,
  ) async {
    final save = await open(core);
    final first = core.session.chooseLanguage('fr');
    core.session.chooseLanguage('es').ignore();
    await core.wait();
    expect((core.server.count(_save), language(core)), (1, 'es'));
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.done(first);
    expect((core.server.count(_save), core.server.sent.last.data, language(core)), (2, '{"language":"es"}', 'es'));
    save.answer(json(200, member(version: 3, language: 'es', timeFormat: 'h24')));
    await core.wait();
    expect((language(core), pending(core), core.state.me!.version), ('es', null, 3));
  });

  coreTest('a copy from before the save on its way does not end the choice to go back', (core) async {
    final save = await open(core);
    final first = core.session.chooseLanguage('fr');
    core.session.chooseLanguage('en').ignore();
    core.socket.say('me.updated', {'me': member()});
    expect(pending(core), isNotNull);
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.done(first);
    expect((core.server.count(_save), core.server.sent.last.data, language(core)), (2, '{"language":"en"}', 'en'));
  });

  coreTest('without an answer the choice stays, and wins over other copies until one confirms it', (core) async {
    await core.open(me: member());
    await core.done(core.session.chooseLanguage('fr'));
    expect(pending(core), isNotNull);
    core.socket.say('me.updated', {'me': member(version: 2, language: 'es')});
    expect((language(core), core.state.me!.version), ('fr', 2));
    core.socket.say('me.updated', {'me': member(version: 3, language: 'fr')});
    expect((language(core), pending(core)), ('fr', null));
    core.socket.say('me.updated', {'me': member(version: 4, language: 'es')});
    expect(language(core), 'es');
  });

  coreTest('a save that was lost is sent again when the live connection returns, and only then', (core) async {
    await core.open(me: member());
    core.socket.hello();
    await core.done(core.session.chooseLanguage('fr'));
    await core.wait(const Duration(minutes: 1));
    expect(core.server.count(_save), 1);
    final save = Held();
    core.server.handlers[_save] = save.call;
    core.socket.drop();
    await core.wait(const Duration(seconds: 2));
    core.socket.hello();
    await core.wait();
    expect(
      (core.server.count(_save), core.server.sent.where((r) => r.method == 'PATCH').last.data),
      (2, '{"language":"fr"}'),
    );
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.wait();
    expect(pending(core), isNull);
    core.socket.drop();
    await core.wait(const Duration(minutes: 1));
    core.socket.hello();
    await core.wait();
    expect(core.server.count(_save), 2);
  });

  coreTest('a connection that returns while the save is on its way sends it again only when that save is lost', (
    core,
  ) async {
    final save = await open(core);
    final choosing = core.session.chooseLanguage('fr');
    core.socket.hello();
    core.socket.drop();
    await core.wait(const Duration(seconds: 2));
    core.socket.hello();
    await core.wait();
    expect(core.server.count(_save), 1);
    // No answer at all: the save is given up.
    await core.wait(Session.patience);
    await core.done(choosing);
    expect((core.server.count(_save), save.waiting), (2, 2));
    await core.wait(Session.patience);
    await core.wait(const Duration(minutes: 1));
    expect(core.server.count(_save), 2);
  });

  coreTest('a late older copy confirms the choice only when it is from after it', (core) async {
    await core.open(me: member(version: 5));
    await core.done(core.session.chooseLanguage('fr'));
    core.socket.say('me.updated', {'me': member(version: 8, language: 'es')});
    core.socket.say('me.updated', {'me': member(version: 4, language: 'fr')});
    expect((language(core), pending(core) == null), ('fr', false));
    core.socket.say('me.updated', {'me': member(version: 7, language: 'fr')});
    expect((language(core), pending(core)), ('es', null));
  });

  coreTest('a save whose answer comes behind a newer copy is confirmed by it', (core) async {
    final save = await open(core);
    final choosing = core.session.chooseLanguage('fr');
    core.socket.say('me.updated', {'me': member(version: 3, language: 'es')});
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.done(choosing);
    expect((language(core), pending(core), core.state.me!.version), ('es', null, 3));
  });

  coreTest('the next start shows the choice and sends it again', (core) async {
    final save = await open(core);
    expect(language(core), 'fr');
    expect(core.server.count(_save), 1);
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.wait();
    expect(pending(core), isNull);
  }, stored: {PendingLanguageStore.key: stored('sam', 'fr')});

  coreTest('the choice of somebody else goes, and is not sent', (core) async {
    await open(core);
    expect((language(core), pending(core)), ('en', null));
    expect(core.server.count(_save), 0);
  }, stored: {PendingLanguageStore.key: stored('alex', 'fr')});

  for (final value in ['nonsense', '[]', '{"member":"sam"}', '{"member":"sam","language":"klingon"}']) {
    coreTest('a stored value that is not ours is nothing: $value', (core) async {
      await open(core);
      expect(language(core), 'en');
      expect(core.server.count(_save), 0);
    }, stored: {PendingLanguageStore.key: value});
  }

  coreTest('sign-out clears the choice, and the late answer changes nothing', (core) async {
    final save = await open(core);
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    final choosing = core.session.chooseLanguage('fr');
    await core.done(core.session.signOut());
    expect(pending(core), isNull);
    save.answer(refusal(422, 'invalid_language'));
    await core.done(choosing);
    expect(core.state, isA<SignedOut>());
    expect(language(core), 'fr');
  });

  coreTest('a save answered after another member signed in leaves the new member as they are', (core) async {
    final save = await open(core);
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'alex', language: 'es'));
    final choosing = core.session.chooseLanguage('fr');
    await core.done(core.session.signOut());
    await core.done(core.session.signIn(email: 'alex@example.test', password: 'p'));
    save.answer(json(200, member(version: 9, language: 'fr')));
    await core.done(choosing);
    expect((core.state.me!.member.id, core.state.me!.version), ('alex', 1));
    expect((language(core), pending(core)), ('es', null));
  });

  coreTest('a save answered in the next session of the same member does not confirm the choice made there', (
    core,
  ) async {
    final save = await open(core);
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(version: 3, language: 'es'));
    final first = core.session.chooseLanguage('fr');
    await core.done(core.session.signOut());
    await core.done(core.session.signIn(email: 'sam@example.test', password: 'p'));
    core.session.chooseLanguage('fr').ignore();
    save.answer(json(200, member(version: 2, language: 'fr')));
    await core.done(first);
    expect((language(core), pending(core)), ('fr', stored('sam', 'fr', after: 3)));
  });

  coreTest("a save's answer about another member is ignored: the cookie changed hands in another tab", (core) async {
    final save = await open(core);
    final choosing = core.session.chooseLanguage('fr');
    save.answer(json(200, member(id: 'alex', version: 9, language: 'fr')));
    await core.done(choosing);
    expect((core.state.me!.member.id, core.state.me!.version), ('sam', 1));
    expect((language(core), pending(core)), ('fr', stored('sam', 'fr')));
  });

  coreTest('another member who took over does not inherit it', (core) async {
    await open(core);
    core.session.chooseLanguage('fr').ignore();
    core.server.handlers[_me] = (_) => json(200, member(id: 'alex', language: 'es'));
    await core.done(core.session.refresh());
    expect((language(core), pending(core)), ('es', null));
  });

  coreTest('nobody is signed in: the choice stays on the device, and nothing is sent', (core) async {
    await core.open();
    await core.done(core.session.chooseLanguage('es'));
    expect((language(core), pending(core)), ('es', null));
    expect(core.server.count(_save), 0);
  });

  coreTest('a language chosen in another tab shows here; one that the app does not have changes nothing', (core) async {
    await core.open();
    core.storage.writeFromTab(languageKey, 'fr');
    expect(language(core), 'fr');
    core.storage.writeFromTab(languageKey, 'klingon');
    expect(language(core), 'fr');
  });
}
