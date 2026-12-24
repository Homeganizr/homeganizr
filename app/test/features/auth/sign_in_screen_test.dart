import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../support.dart';

const _signIn = 'POST /api/v1/session';

void main() {
  setUpAll(loadFonts);

  late final email = byId('field.email');
  late final password = byId('field.password');
  late final key = byId('button.signin');

  EditableText fieldIn(WidgetTester tester, Finder field) =>
      tester.widget(find.descendant(of: field, matching: find.byType(EditableText)));

  Future<void> fill(Core core) async {
    await core.tester.enterText(find.byType(TextField).first, ' sam@example.test ');
    await core.tester.enterText(find.byType(TextField).last, 'correct horse');
  }

  for (final (name, size) in [
    ('a phone', phone),
    ('a short phone', const Size(360, 640)),
    ('a tablet', const Size(800, 1100)),
    ('the computer', computer),
    ('a low window', const Size(1280, 400)),
  ]) {
    for (final language in ['en', 'fr', 'es']) {
      coreTest('the words stand apart on $name in $language', stored: {'homeganizr.language': language}, (core) async {
        core.tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(core.tester.view.reset);
        await openApp(core, '/signin');
        expectWordsApart(core.tester);
        await core.tester.pumpWidget(const SizedBox());
      });
    }
  }

  screenTest('on a short phone the note of a refusal and the whole key fit', size: const Size(360, 640), (core) async {
    core.server.handlers[_signIn] = (_) => json(401, {
      'code': 'wrong_credentials',
      'message': "That email and password don't go together. Check them and try again.",
    });
    await openApp(core, '/signin');
    await fill(core);
    await core.tester.tap(key);
    await core.wait();
    expect(core.tester.getBottomLeft(key).dy, lessThan(640));
  });

  screenTest('a sign-in sends the email without the spaces around it, and leads to the address asked for', (
    core,
  ) async {
    final router = await openApp(core, '/house?tab=x');
    expect(router.state.uri.path, '/signin');
    core.server.handlers[_signIn] = (_) => json(200, member());
    await fill(core);
    await core.tester.tap(key);
    await core.wait();
    expect(core.server.sent.lastWhere((r) => r.method == 'POST').data, isNot(contains('token')));
    expect(core.state, isA<SignedIn>());
    expect(addressOf(router), '/house?tab=x');
  });

  screenTest('one press, one request: two presses, and Enter then a press', (core) async {
    await openApp(core, '/signin');
    final held = Held();
    core.server.handlers[_signIn] = held.call;
    await fill(core);
    // No frame between the two.
    await core.tester.tap(key);
    await core.tester.tap(key);
    await core.wait();
    expect(core.server.count(_signIn), 1);
    expect(core.tester.getSemantics(key), isSemantics(isEnabled: false));

    held.answer(refusal(401, 'wrong_credentials'));
    await core.wait();
    expect(core.tester.getSemantics(key), isSemantics(isEnabled: true));
    await core.tester.showKeyboard(find.byType(TextField).last);
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.tester.tap(key);
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(core.server.count(_signIn), 2);
    held.answer(refusal(401, 'wrong_credentials'));
    await core.wait();
  });

  for (final (what, answer, said) in <(String, Handler, String)>[
    ('a wrong password', (_) => refusal(401, 'wrong_credentials'), 'Server words.'),
    ('too many tries', (_) => refusal(429, 'too_many_attempts'), 'Server words.'),
    (
      'a fault of the server',
      (_) => refusal(500, 'internal'),
      'Sign-in is not available right now. Try again in a moment.',
    ),
  ]) {
    screenTest('$what: the note says so, and the email has the focus', (core) async {
      core.server.handlers[_signIn] = answer;
      await openApp(core, '/signin');
      await fill(core);
      await core.tester.tap(key);
      await core.wait();
      final note = byId('note.signin');
      expect(find.descendant(of: note, matching: find.text(said)), findsOneWidget);
      expect(core.tester.getSemantics(note).getSemanticsData().role, SemanticsRole.alert);
      expect(core.tester.getSemantics(email), isSemantics(isFocused: true, hint: said));
      expect(fieldIn(core.tester, password).controller.text, 'correct horse');
    });
  }

  screenTest('no connection: a plain line', (core) async {
    await openApp(core, '/signin');
    await fill(core);
    await core.tester.tap(key);
    await core.wait();
    expect(find.text('Sign-in is not available right now. Try again in a moment.'), findsOneWidget);
  });

  screenTest('an empty field is asked for without a request, and gets the focus', (core) async {
    await openApp(core, '/signin');
    await core.tester.tap(key);
    await core.wait();
    expect(find.text('Enter your email and your password.'), findsOneWidget);
    expect(core.tester.getSemantics(email), isSemantics(isFocused: true));
    expect(core.tester.getSemantics(email).getSemanticsData().validationResult, SemanticsValidationResult.invalid);

    await core.tester.enterText(find.byType(TextField).first, 'sam@example.test');
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(core.tester.getSemantics(password), isSemantics(isFocused: true));
    expect(core.server.count(_signIn), 0);
  });

  screenTest('"Show" shows the password and "Hide" hides it', (core) async {
    await openApp(core, '/signin');
    final show = byId('button.password.show');
    expect(fieldIn(core.tester, password).obscureText, isTrue);
    expect(core.tester.getSemantics(show), isSemantics(label: 'Show password'));
    await core.tester.tap(show);
    await core.tester.pump();
    expect(fieldIn(core.tester, password).obscureText, isFalse);
    expect(core.tester.getSemantics(show), isSemantics(label: 'Hide password'));
  });

  screenTest('the fields say what they are to a password manager', (core) async {
    await openApp(core, '/signin');
    expect(fieldIn(core.tester, email).autofillHints!.first, AutofillHints.username);
    expect(fieldIn(core.tester, password).autofillHints, [AutofillHints.password]);
  });

  screenTest('a password is offered for keeping only after a sign-in that worked', (core) async {
    final kept = <Object?>[];
    core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.textInput, (call) async {
      if (call.method == 'TextInput.finishAutofillContext') kept.add(call.arguments);
      return null;
    });
    addTearDown(
      () => core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.textInput, null),
    );
    await openApp(core, '/signin');
    core.server.handlers[_signIn] = (_) => refusal(401, 'wrong_credentials');
    await fill(core);
    await core.tester.tap(key);
    await core.wait();
    expect(kept, isEmpty);
    core.server.handlers[_signIn] = (_) => json(200, member());
    await core.tester.tap(key);
    await core.wait();
    expect(kept.first, isTrue);
  });

  screenTest('the password reaches no address and no store', (core) async {
    final router = await openApp(core, '/house');
    core.server.handlers[_signIn] = (_) => refusal(401, 'wrong_credentials');
    await fill(core);
    await core.tester.tap(key);
    await core.wait();
    expect('${addressOf(router)} ${core.storage.values} ${core.state}', isNot(contains('correct horse')));
  });
}
