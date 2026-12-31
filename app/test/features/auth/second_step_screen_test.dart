import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/auth/links/email_links.dart';
import 'package:homeganizr/features/auth/second_step_screen.dart';

import '../me/form_steps.dart';
import '../password_field.dart';
import '../support.dart';
import '../two_step_entries.dart';

const _reset = 'POST /api/v1/password-resets';
const _digits = '123 456';

void main() {
  setUpAll(loadFonts);

  late final step = find.byType(SecondStepScreen);
  late final editor = find.descendant(of: byId('field.code'), matching: find.byType(EditableText));

  /// To the second step with a right password.
  Future<String Function()> open(Core core, [String path = '/signin']) async {
    core.server.handlers[signInRequest] = (_) => secondStep();
    final router = await openApp(core, path);
    await typeIn(core, 'email', 'sam@example.test');
    await typeIn(core, 'password', 'correct horse');
    await press(core, 'button.signin');
    await core.wait();
    expect(step, findsOneWidget);
    return () => addressOf(router);
  }

  for (final size in [phone, computer]) {
    screenTest('at ${size.width}px a code follows the password, and one request sends it with the proof', (core) async {
      final held = Held();
      core.server.handlers[secondStepRequest] = held.call;
      final address = await open(core, '/house');
      expect(core.state, isA<SignedOut>());
      expect(address(), '/signin?from=%2Fhouse');
      expect(isFocused(core.tester, 'field.code'), isTrue);
      expect(find.text('Two-step sign-in'), findsOneWidget);
      expect(find.text('Server words about a code.'), findsNothing);
      expectWordsApart(core.tester, within: find.byType(PageScroll));

      await typeIn(core, 'code', _digits);
      await press(core, 'button.second-step', times: 2);
      await core.tester.testTextInput.receiveAction(TextInputAction.go);
      await core.wait();
      expect(core.server.count(secondStepRequest), 1);
      expect(isBusy(core, 'second-step'), isTrue);
      expect(lastBody(core, 'POST'), {'proof': theProof, 'code': _digits});
      held.answer(json(200, member()));
      await core.wait();
      expect(core.state, isA<SignedIn>());
      expect(address(), '/house');
    }, size: size);
  }

  screenTest('the proof and the code are in no address, no header and no store', (core) async {
    core.server.handlers[secondStepRequest] = (_) => refusal(422, 'wrong_code');
    final address = await open(core);
    await typeIn(core, 'code', '654321');
    await press(core, 'button.second-step');
    final elsewhere = [
      for (final request in core.server.sent) '${request.uri} ${request.headers} ${request.extra}',
      '${core.storage.values} ${core.state} ${address()}',
    ].join();
    expect(elsewhere, isNot(contains(theProof)));
    expect(elsewhere, isNot(contains('654321')));
  });

  screenTest('the keyboard has digits, offers the code of a message and learns nothing', (core) async {
    await open(core);
    await core.tester.showKeyboard(editor);
    final told = core.tester.testTextInput.setClientArgs!;
    expect((told['inputType'] as Map)['name'], 'TextInputType.number');
    expect((told['autofill'] as Map)['hints'], ['oneTimeCode']);
    expect(told['enableIMEPersonalizedLearning'], isFalse);

    await press(core, 'button.code.kind');
    expect(isFocused(core.tester, 'field.code'), isTrue);
    expect(find.text('Recovery code'), findsOneWidget);
    await core.tester.showKeyboard(editor);
    final then = core.tester.testTextInput.setClientArgs!;
    expect((then['inputType'] as Map)['name'], isNot('TextInputType.number'));
    expect(then['enableIMEPersonalizedLearning'], isFalse);
  });

  screenTest('a recovery code goes as it is typed, and back again the field takes digits', (core) async {
    core.server.handlers[secondStepRequest] = (_) => json(200, member());
    await open(core);
    await typeIn(core, 'code', '12');
    await press(core, 'button.code.kind');
    expect(typedIn(core, 'code'), isEmpty);
    await press(core, 'button.code.kind');
    expect(find.text('Code from your authenticator app'), findsOneWidget);
    await press(core, 'button.code.kind');
    await typeIn(core, 'code', theCodes.first);
    await press(core, 'button.second-step');
    expect(lastBody(core, 'POST'), {'proof': theProof, 'code': theCodes.first});
    expect(core.state, isA<SignedIn>());
  });

  for (final typed in ['', '12345', '12345a', theCodes.first]) {
    screenTest('"$typed" is no code of the app: it is not sent', (core) async {
      await open(core);
      await typeIn(core, 'code', typed);
      await press(core, 'button.second-step');
      expect(core.server.count(secondStepRequest), 0);
      expect(inPart('note.second-step', 'Type the 6 digits'), findsOneWidget);
      expect(isFocused(core.tester, 'field.code'), isTrue);
    });
  }

  screenTest('a wrong code empties the field, keeps the step and says why', (core) async {
    core.server.handlers[secondStepRequest] = (_) => refusal(422, 'wrong_code');
    await open(core);
    await typePassword(core, 'code', '111111');
    await press(core, 'button.second-step');
    expect(inPart('note.second-step', 'Server words.'), findsOneWidget);
    expect(typedIn(core, 'code'), isEmpty);
    expect(isFocused(core.tester, 'field.code'), isTrue);
    expect(await typedOnIn(core, 'code', '222222'), '222222');
    await press(core, 'button.second-step');
    expect(core.server.count(secondStepRequest), 2);
    expect(await undoneIn(core, 'code'), isEmpty);
  });

  screenTest('a wait stays on the step, without the way out by email', (core) async {
    core.server.handlers[secondStepRequest] = (_) => refusal(429, 'too_many_attempts');
    await open(core);
    await typeIn(core, 'code', _digits);
    await press(core, 'button.second-step');
    expect(step, findsOneWidget);
    expect(inPart('note.second-step', 'Server words.'), findsOneWidget);
    expect(find.textContaining('get a link by email'), findsNothing);
    expect(byId('link.forgot.paused'), findsNothing);
  });

  screenTest('without an answer the recovery code stays', (core) async {
    await open(core);
    await press(core, 'button.code.kind');
    await typeIn(core, 'code', theCodes.first);
    await press(core, 'button.second-step');
    expect(inPart('note.second-step', 'Sign-in is not available right now.'), findsOneWidget);
    expect(typedIn(core, 'code'), theCodes.first);
  });

  screenTest('a step that is over leads back to the password, with the email and the words of the server', (
    core,
  ) async {
    core.server.handlers[secondStepRequest] = (_) => refusal(410, 'second_step_over');
    await open(core);
    await typeIn(core, 'code', _digits);
    await press(core, 'button.second-step');
    expect(step, findsNothing);
    expect(inPart('note.signin', 'Server words.'), findsOneWidget);
    expect(typedIn(core, 'email'), 'sam@example.test');
    expect(typedIn(core, 'password'), isEmpty);
    expect(isFocused(core.tester, 'field.password'), isTrue);
  });

  screenTest('Back returns to the password without a note, and a sign-in can start again at once', (core) async {
    final held = Held();
    core.server.handlers[secondStepRequest] = held.call;
    await open(core);
    await typeIn(core, 'code', _digits);
    await press(core, 'button.second-step');
    await press(core, 'link.back');
    expect(step, findsNothing);
    expect(typedIn(core, 'email'), 'sam@example.test');
    expect(typedIn(core, 'password'), isEmpty);
    await typeIn(core, 'password', 'correct horse');
    held.answer(refusal(422, 'wrong_code'));
    await core.wait();
    await press(core, 'button.signin');
    expect(core.server.count(signInRequest), 2);
    expect(step, findsOneWidget);
  });

  screenTest('leaving the screen ends the step', (core) async {
    core.server.handlers[signInRequest] = (_) => secondStep();
    final router = await openApp(core, '/signin');
    await typeIn(core, 'email', 'sam@example.test');
    await typeIn(core, 'password', 'correct horse');
    await press(core, 'button.signin');
    router.go('/forgot-password');
    await core.wait();
    router.go('/signin');
    await core.wait();
    expect(step, findsNothing);
    expect(byId('button.signin'), findsOneWidget);
  });

  group('after a new password', () {
    EmailLinks linksOf(Core core) => core.container.read(emailLinksProvider);

    Future<String Function()> openReset(Core core) async {
      core.server.handlers[_reset] = (_) => secondStep();
      linksOf(core).open(resetPasswordPath, '#token=secret');
      final router = await openApp(core, resetPasswordPath);
      await typeIn(core, 'password', 'a brand new one');
      await press(core, 'button.submit');
      await core.wait();
      return () => addressOf(router);
    }

    screenTest('the same step says that it is saved, and then Now opens', (core) async {
      core.server.handlers[secondStepRequest] = (_) => json(200, member());
      final address = await openReset(core);
      expect(step, findsOneWidget);
      expect(find.textContaining('Your new password is saved.'), findsOneWidget);
      expect(address(), resetPasswordPath);
      expect(linksOf(core).holds(linksOf(core).entryAt(resetPasswordPath)), isFalse);
      await typeIn(core, 'code', _digits);
      await press(core, 'button.second-step', times: 2);
      await core.wait();
      expect(core.server.count(secondStepRequest), 1);
      expect(core.state, isA<SignedIn>());
      expect(address(), '/now');
    });

    screenTest('a wrong code keeps the step; when it is over, the way on is the sign-in screen', (core) async {
      core.server.handlers[secondStepRequest] = (_) => refusal(422, 'wrong_code');
      final address = await openReset(core);
      await typeIn(core, 'code', _digits);
      await press(core, 'button.second-step');
      expect(step, findsOneWidget);
      core.server.handlers[secondStepRequest] = (_) => refusal(410, 'second_step_over');
      await typeIn(core, 'code', _digits);
      await press(core, 'button.second-step');
      expect(step, findsNothing);
      expect(find.text('Server words.'), findsOneWidget);
      await press(core, 'link.way-out');
      expect(address(), '/signin');
    });
  });

  for (final language in ['en', 'fr', 'es']) {
    for (final scale in [1.0, 3.12]) {
      coreTest('the words stand apart in $language, $scale times as large', stored: {'homeganizr.language': language}, (
        core,
      ) async {
        core.tester.view
          ..physicalSize = const Size(375, 6000)
          ..devicePixelRatio = 1;
        addTearDown(core.tester.view.reset);
        core.tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(core);
        expectWordsApart(core.tester, within: find.byType(PageScroll));
        await press(core, 'button.code.kind');
        await press(core, 'button.second-step');
        expectWordsApart(core.tester, within: find.byType(PageScroll));
        await core.tester.pumpWidget(const SizedBox());
        await core.wait();
      });
    }
  }
}
