import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';

import '../demo.dart';
import '../support.dart';

const _signIn = 'POST /api/v1/session';
const _noEmail = 'No email is sent from this demo.';

void main() {
  setUpAll(loadFonts);

  late final block = byId('note.demo.sign-in');
  late final fill = byId('button.demo-fill');
  String typed(Core core, String field) => core.tester
      .widget<EditableText>(find.descendant(of: byId('field.$field'), matching: find.byType(EditableText)))
      .controller
      .text;

  for (final size in [phone, computer]) {
    screenTest('a public demo shows its sign-in; the key types it and sends nothing, at ${size.width}', size: size, (
      core,
    ) async {
      onDemo(core, 'public');
      core.server.handlers[_signIn] = (_) => json(200, member());
      await openApp(core, '/signin');
      for (final words in [demoEmail, demoPassword]) {
        expect(find.descendant(of: block, matching: find.textContaining(words)), findsOneWidget);
      }
      expect((typed(core, 'email'), typed(core, 'password')), ('', ''));
      await core.tester.ensureVisible(fill);
      await core.wait();
      await core.tester.tap(fill);
      await core.tester.tap(fill);
      await core.wait(const Duration(milliseconds: 100));
      expect((typed(core, 'email'), typed(core, 'password')), (demoEmail, demoPassword));
      expect(saidIn(core.tester), contains('The email and the password are filled in.'));
      expect(core.server.count(_signIn), 0);
      expect(core.state, isA<SignedOut>());

      await core.tester.ensureVisible(byId('button.signin'));
      await core.wait();
      await core.tester.tap(byId('button.signin'));
      await core.wait();
      final request = core.server.sent.lastWhere((request) => request.method == 'POST');
      expect(bodyOf(request), {'email': demoEmail, 'password': demoPassword});
      expect(core.state, isA<SignedIn>());
    });
  }

  screenTest('the key takes the note of an empty form away', (core) async {
    onDemo(core, 'public');
    await openApp(core, '/signin');
    await core.tester.tap(byId('button.signin'));
    await core.wait();
    expect(find.text('Enter your email and your password.'), findsOneWidget);
    await core.tester.ensureVisible(fill);
    await core.wait();
    await core.tester.tap(fill);
    await core.wait();
    expect(find.text('Enter your email and your password.'), findsNothing);
  });

  for (final kind in [null, 'store', 'public']) {
    screenTest('the sign-in screen of ${kind ?? 'a normal server'} promises an email only when one comes', (
      core,
    ) async {
      onDemo(core, kind);
      core.server.handlers[_signIn] = (_) => refusal(429, 'too_many_attempts');
      await openApp(core, '/signin');
      expect(block, kind == 'public' ? findsOneWidget : findsNothing);
      expect(fill, kind == 'public' ? findsOneWidget : findsNothing);
      expect(find.textContaining('They will send you a link'), kind == null ? findsOneWidget : findsNothing);
      expect(find.text(_noEmail), kind == null ? findsNothing : findsOneWidget);

      await core.tester.enterText(find.byType(EditableText).first, 'sam@example.test');
      await core.tester.enterText(find.byType(EditableText).last, 'correct horse');
      await core.tester.ensureVisible(byId('button.signin'));
      await core.wait();
      await core.tester.tap(byId('button.signin'));
      await core.wait();
      expect(find.textContaining('Server words.'), findsOneWidget);
      expect(byId('link.forgot.paused'), kind == null ? findsOneWidget : findsNothing);
    });

    screenTest('"Forgot your password?" of ${kind ?? 'a normal server'}', (core) async {
      onDemo(core, kind);
      final router = await openApp(core, '/forgot-password');
      expect(byId('note.demo.forgot'), kind == null ? findsNothing : findsOneWidget);
      expect(byId('field.email'), kind == null ? findsOneWidget : findsNothing);
      expect(byId('button.submit'), kind == null ? findsOneWidget : findsNothing);
      await core.tester.tap(byId('link.signin'));
      await core.wait();
      expect(addressOf(router), '/signin');
    });

    screenTest('a link that cannot be used, of ${kind ?? 'a normal server'}', (core) async {
      onDemo(core, kind);
      final router = await openApp(core, '/join');
      for (final path in ['/join', '/reset-password', '/confirm-email']) {
        router.go(path);
        await core.wait();
        expect(find.text(_noEmail), kind == null ? findsNothing : findsOneWidget, reason: path);
      }
    });
  }

  screenTest('the server says why it sends no link when the app does not know of the demo', (core) async {
    core.server.handlers['POST /api/v1/password-reset-requests'] = (_) => refusal(403, 'not_in_public_demo');
    await openApp(core, '/forgot-password');
    await core.tester.enterText(find.byType(EditableText), 'sam@example.test');
    await core.tester.tap(byId('button.submit'));
    await core.wait();
    expect(find.text('Server words.'), findsOneWidget);
  });

  for (final width in [320.0, 375.0, 1280.0]) {
    for (final language in ['en', 'fr', 'es']) {
      for (final path in ['/signin', '/forgot-password']) {
        coreTest('$path stands apart at $width in $language', stored: {'homeganizr.language': language}, (core) async {
          core.tester.view
            ..physicalSize = Size(width, 900)
            ..devicePixelRatio = 1;
          addTearDown(core.tester.view.reset);
          onDemo(core, 'public');
          await openApp(core, path);
          expect(find.byType(DashedRule), path == '/signin' ? findsWidgets : anything);
          expectWordsApart(core.tester);
          await core.tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
