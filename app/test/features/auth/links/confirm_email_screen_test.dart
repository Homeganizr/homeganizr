import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/auth/links/email_links.dart';

import '../../password_field.dart';
import '../../support.dart';

const _password = ' correct horse ';
const _confirm = 'POST /api/v1/email-confirmations';

void main() {
  setUpAll(loadFonts);

  late final key = byId('button.submit');
  late final heading = byId('heading.page');

  EmailLinks linksOf(Core core) => core.container.read(emailLinksProvider);

  Future<String Function()> openLink(Core core, {String? token = 'secret', Map<String, Object?>? me}) async {
    token == null ? linksOf(core).show(confirmEmailPath, null) : linksOf(core).open(confirmEmailPath, '#token=$token');
    final router = await openApp(core, confirmEmailPath, me: me);
    return () => addressOf(router);
  }

  Future<void> press(Core core, {int times = 1, String password = _password}) async {
    await typePassword(core, 'password', password);
    for (var i = 0; i < times; i++) {
      await core.tester.tap(key);
    }
    await core.wait();
  }

  for (final signedIn in [false, true]) {
    final who = signedIn ? 'a member' : 'nobody';
    screenTest('$who: opening the link confirms nothing; two presses send one request, and nobody is signed in by it', (
      core,
    ) async {
      final held = Held();
      core.server.handlers[_confirm] = held.call;
      final address = await openLink(core, me: signedIn ? member() : null);
      expect(core.server.count(_confirm), 0);
      expect(core.tester.getSemantics(heading), isSemantics(isFocused: true));
      await press(core, times: 2);
      await core.tester.testTextInput.receiveAction(TextInputAction.go);
      await core.wait();
      expect(core.server.count(_confirm), 1);
      expect(bodyOf(core.server.sent.lastWhere((r) => r.method == 'POST')), {'token': 'secret', 'password': _password});
      held.answer(noContent());
      await core.wait();
      expect(find.text('Your email is changed'), findsOneWidget);
      expect(key, findsNothing);
      expect(core.state, signedIn ? isA<SignedIn>() : isA<SignedOut>());
      expect(address(), confirmEmailPath);
      final elsewhere = [
        for (final request in core.server.sent) '${request.uri} ${request.headers}',
        '${core.storage.values} ${core.state} ${address()}',
      ].join();
      expect(elsewhere, isNot(contains('secret')));
      expect(elsewhere, isNot(contains(_password.trim())));
      expect(linksOf(core).holds(linksOf(core).entryAt(confirmEmailPath)), isFalse);

      await core.tester.tap(byId('link.way-out'));
      await core.wait();
      expect(address(), signedIn ? '/me' : '/signin');
    });
  }

  screenTest('a link that was used, replaced or is over, and no link, show one plain screen', (core) async {
    core.server.handlers[_confirm] = (_) => refusal(410, 'email_change_link_unusable');
    await openLink(core);
    await press(core);
    expect(key, findsNothing);
    expect(find.textContaining('A link works once'), findsOneWidget);
    expect(core.tester.getSemantics(heading), isSemantics(isFocused: true));
    linksOf(core).open(confirmEmailPath, '#token=next');
    await core.wait();
    expect(key, findsOneWidget);
    linksOf(core).show(confirmEmailPath, null);
    await core.wait();
    expect(key, findsNothing);
    expect(byId('link.way-out'), findsOneWidget);
  });

  String typed(Core core) => core.tester.widget<EditableText>(find.byType(EditableText)).controller.text;

  screenTest('without a password nothing is sent; a wrong one is emptied and the link stays', (core) async {
    core.server.handlers[_confirm] = (_) => refusal(422, 'wrong_password');
    await openLink(core);
    await press(core, password: '');
    expect(core.server.count(_confirm), 0);
    expect(isFocused(core.tester, 'field.password'), isTrue);
    await press(core);
    expect(core.server.count(_confirm), 1);
    expect(find.text("That password isn't right. Check it and try again."), findsOneWidget);
    expect(typed(core), isEmpty);
    expect(isFocused(core.tester, 'field.password'), isTrue);
    expect(await undoneIn(core, 'password'), isEmpty);
    core.server.handlers[_confirm] = (_) => noContent();
    await press(core);
    expect(find.text('Your email is changed'), findsOneWidget);
  });

  screenTest('what went wrong with one link is not said at the next', (core) async {
    core.server.handlers[_confirm] = (_) => refusal(500, 'internal');
    await openLink(core);
    await press(core);
    expect(find.textContaining('Try again in a moment.'), findsOneWidget);
    linksOf(core).open(confirmEmailPath, '#token=next');
    await core.wait();
    expect(key, findsOneWidget);
    expect(find.textContaining('Try again in a moment.'), findsNothing);
  });

  screenTest('a wait or a failure keeps the link and the key', (core) async {
    await openLink(core);
    core.server.handlers[_confirm] = (_) => refusal(429, 'too_many_attempts');
    await press(core);
    expect(find.text('Server words.'), findsOneWidget);
    core.server.handlers[_confirm] = (_) => refusal(500, 'internal');
    await press(core);
    expect(find.text('Server words.'), findsNothing);
    expect(find.textContaining('Try again in a moment.'), findsOneWidget);
    core.server.handlers[_confirm] = (_) => noContent();
    await press(core);
    expect(find.text('Your email is changed'), findsOneWidget);
  });

  for (final language in ['en', 'fr', 'es']) {
    coreTest('the words stand apart in $language', stored: {'homeganizr.language': language}, (core) async {
      addTearDown(core.tester.view.reset);
      core.tester.view.devicePixelRatio = 1;
      for (final size in [const Size(320, 640), phone, computer]) {
        core.tester.view.physicalSize = size;
        core.server.handlers[_confirm] = (_) => noContent();
        await openLink(core);
        expectWordsApart(core.tester);
        await press(core);
        expectWordsApart(core.tester);
        linksOf(core).show(confirmEmailPath, null);
        await core.wait();
        expectWordsApart(core.tester);
      }
      await core.tester.pumpWidget(const SizedBox());
      await core.wait();
    });
  }
}
