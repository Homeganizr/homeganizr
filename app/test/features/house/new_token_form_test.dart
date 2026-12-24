import 'dart:math';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/rendering.dart' show PipelineOwner;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/query/answer.dart';
import 'package:homeganizr/features/house/agent_queries.dart';

import '../password_field.dart';
import '../support.dart';
import 'agents_entries.dart' as sent;

const _create = 'POST /api/v1/agent-tokens';
const _tokens = 'GET /api/v1/agent-tokens';
const _password = 'correct horse';

/// Made at run time: nothing that looks like a token is ever written in the repository.
final _secret = 'secret-${Random().nextInt(1 << 32)}-${Random().nextInt(1 << 32)}';

ResponseBody _created() => json(201, {'token': sent.token('Pantry'), 'secret': _secret});

void main() {
  setUpAll(loadFonts);

  /// What the app wrote to the console.
  late List<String> console;

  void formTest(String name, Future<void> Function(Core core) body) => screenTest(name, (core) async {
    console = [];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => console.add('$message');
    try {
      core.server.handlers['GET /api/v1/agent-settings'] = (_) => json(200, sent.limits());
      core.server.handlers[_tokens] = (_) => json(200, <Object?>[]);
      await body(core);
    } finally {
      debugPrint = print;
    }
  });

  TextEditingController fieldOf(Core core, String id) => core.tester
      .widget<EditableText>(find.descendant(of: byId('field.$id'), matching: find.byType(EditableText)))
      .controller;

  Future<void> type(Core core, {String name = ' Pantry ', String password = _password}) async {
    await core.tester.enterText(byId('field.token.name'), name);
    await core.tester.enterText(byId('field.token.password'), password);
    // The page scrolls to the field.
    await core.wait(const Duration(seconds: 1));
  }

  Future<void> press(Core core, String id) async {
    // A field that has just got the focus scrolls into view first.
    await core.wait(const Duration(seconds: 1));
    await core.tester.ensureVisible(byId(id));
    await core.wait();
    await core.tester.tap(byId(id));
    await core.wait();
  }

  Future<void> another(Core core) async {
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'vera'));
    await core.done(core.session.refresh());
    await core.wait();
  }

  /// Neither the page, nor what a screen reader gets, nor a field, the storage, the console, the list of tokens or the address
  /// holds [words].
  void expectNowhere(Core core, String words, {String? address}) {
    final trees = StringBuffer();
    void visit(PipelineOwner owner) {
      final root = owner.semanticsOwner?.rootSemanticsNode;
      if (root != null) trees.writeln(root.toStringDeep());
      owner.visitChildren(visit);
    }

    visit(core.tester.binding.rootPipelineOwner);
    expect(trees.toString(), contains('heading.page'), reason: 'the semantics were read');
    expect(trees.toString(), isNot(contains(words)));
    for (final field in core.tester.widgetList<EditableText>(find.byType(EditableText, skipOffstage: false))) {
      expect(field.controller.text, isNot(contains(words)));
    }
    expect(find.textContaining(words, findRichText: true, skipOffstage: false), findsNothing);
    expect(core.storage.values.toString(), isNot(contains(words)));
    expect(console.join('\n'), isNot(contains(words)));
    expect(address ?? '', isNot(contains(words)));
    final Answer(:data, :failure) = core.container.read(agentTokenListProvider);
    expect('$data $failure', isNot(contains(words)));
  }

  formTest('it sends what was chosen, then shows the token in place of the form, with the focus', (core) async {
    await openApp(core, '/house', me: member());
    await type(core);
    await press(core, 'choice.token.days.days30');
    await press(core, 'button.token.tools');
    await press(core, 'toggle.token.tool.get_now');
    core.server.handlers[_create] = (_) => _created();
    final reads = core.server.count(_tokens);
    await press(core, 'button.token.create');
    expect(bodyOf(core.server.sent.lastWhere((request) => request.method == 'POST')), {
      'password': _password,
      'name': 'Pantry',
      'access': 'read',
      'lifetime_days': 30,
      'tools': ['get_me', 'list_items'],
    });
    expect(fieldOf(core, 'token.secret').text, _secret);
    expect(find.text('Good until Sat 1 Mar 2031.'), findsOneWidget);
    expect(byId('button.token.create'), findsNothing);
    expect(byId('field.token.password'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'your new token');
    expect(core.server.count(_tokens), reads + 1);
    expectNowhere(core, _password);
    await core.wait(const Duration(milliseconds: 100));
    expect(saidIn(core.tester), ['Token Pantry created. It is shown once, below.']);
  });

  formTest('the keyboard learns nothing of the password', (core) async {
    await openApp(core, '/house', me: member());
    expect(await isLearnedFrom(core, 'token.password'), isFalse);
  });

  formTest('two presses, or Enter and a press, send one request; the form is read-only meanwhile', (core) async {
    await openApp(core, '/house', me: member());
    await type(core);
    final held = Held();
    core.server.handlers[_create] = held.call;
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.tester.ensureVisible(byId('button.token.create'));
    await core.tester.pump();
    await core.tester.tap(byId('button.token.create'));
    await core.tester.tap(byId('button.token.create'));
    await core.wait();
    expect(core.server.count(_create), 1);
    for (final field in ['token.name', 'token.password']) {
      expect(core.tester.getSemantics(byId('field.$field')), isSemantics(isReadOnly: true));
    }
    held.answer(_created());
    await core.wait();
    expect(core.server.count(_create), 1);
    expect(byId('field.token.secret'), findsOneWidget);
  });

  formTest('no name, no tool or no password: a note, and nothing is sent', (core) async {
    await openApp(core, '/house', me: member());
    await press(core, 'button.token.create');
    expect(find.text('Give the token a name.'), findsOneWidget);
    expect(core.tester.getSemantics(byId('field.token.name')), isSemantics(isFocused: true));

    await type(core, password: '');
    expect(find.text('Give the token a name.'), findsNothing);
    await press(core, 'button.token.create');
    expect(find.text('Type your password to go on.'), findsOneWidget);
    expect(core.tester.getSemantics(byId('field.token.password')), isSemantics(isFocused: true));

    await press(core, 'button.token.tools');
    for (final tool in ['get_me', 'get_now', 'list_items']) {
      await press(core, 'toggle.token.tool.$tool');
    }
    await press(core, 'button.token.create');
    expect(find.text('Choose at least one tool.'), findsOneWidget);
    expect(core.server.count(_create), 0);
  });

  formTest('a wrong password, or a wait, empties that field alone and says so there', (core) async {
    await openApp(core, '/house', me: member());
    for (final (status, code, words) in [
      (422, 'wrong_password', "That password isn't right. Check it and try again."),
      (429, 'too_many_attempts', 'Server words.'),
    ]) {
      core.server.handlers[_create] = (_) => refusal(status, code);
      await type(core);
      await press(core, 'button.token.create');
      expect(find.text(words), findsOneWidget);
      expect(fieldOf(core, 'token.password').text, isEmpty);
      expect(fieldOf(core, 'token.name').text, ' Pantry ');
      expect(core.tester.getSemantics(byId('field.token.password')), isSemantics(isFocused: true));
    }
  });

  for (final (what, code) in [('the password', 'wrong_password'), ('the name', 'invalid_name')]) {
    formTest('a late refusal about $what leaves the focus in the field that is being typed in', (core) async {
      await openApp(core, '/house', me: member());
      final held = Held();
      core.server.handlers[_create] = held.call;
      await type(core);
      await press(core, 'button.token.create');
      await core.tester.enterText(byId('field.member.name'), 'No');
      held.answer(refusal(422, code));
      await core.wait(const Duration(seconds: 1));
      expect(byId('button.token.create'), findsOneWidget);
      expect(isFocused(core.tester, 'field.member.name'), isTrue);
      expect(await typedOnIn(core, 'member.name', 'Noah'), 'Noah');
    });
  }

  formTest('a token that is made late does not close the field that is being typed in', (core) async {
    final router = await openApp(core, '/house', me: member());
    final held = Held();
    core.server.handlers[_create] = held.call;
    await type(core);
    await press(core, 'button.token.create');
    await core.tester.enterText(byId('field.member.name'), 'No');
    core.tester.testTextInput.log.clear();
    held.answer(_created());
    await core.wait(const Duration(seconds: 1));
    expect(byId('field.token.secret'), findsOneWidget);
    // The browser answers this by closing the text field in use, whichever it is.
    bool ended() => core.tester.testTextInput.log.any((call) => call.method == 'TextInput.finishAutofillContext');
    expect(ended(), isFalse);
    expect(await typedOnIn(core, 'member.name', 'Noah'), 'Noah');
    router.go('/upcoming');
    await core.wait(const Duration(seconds: 1));
    expect(ended(), isTrue, reason: 'the browser forgets the password when the form goes');
  });

  formTest('a name with a tab goes to the server as it is, which says what is wrong', (core) async {
    await openApp(core, '/house', me: member());
    core.server.handlers[_create] = (_) => refusal(422, 'invalid_name');
    await type(core, name: ' Pantry\t ');
    await press(core, 'button.token.create');
    expect(bodyOf(core.server.sent.lastWhere((r) => r.method == 'POST')), containsPair('name', 'Pantry\t'));
  });

  for (final (status, code) in [(422, 'wrong_password'), (429, 'too_many_attempts')]) {
    formTest('after a refusal ($code), undo does not bring the password back', (core) async {
      await openApp(core, '/house', me: member());
      core.server.handlers[_create] = (_) => refusal(status, code);
      await type(core);
      await typePassword(core, 'token.password', _password);
      await press(core, 'button.token.create');
      expect(core.server.count(_create), 1);
      expect(await undoneIn(core, 'token.password'), isEmpty);
    });
  }

  formTest('after a token was made and put away, undo does not bring the password back', (core) async {
    await openApp(core, '/house', me: member());
    core.server.handlers[_create] = (_) => _created();
    await type(core);
    await press(core, 'button.token.create');
    await press(core, 'button.token.done');
    expect(await undoneIn(core, 'token.password'), isEmpty);
  });

  formTest('after Enter and a wrong password, the next one can be typed at once', (core) async {
    await openApp(core, '/house', me: member());
    core.server.handlers[_create] = (_) => refusal(422, 'wrong_password');
    await type(core, password: 'not it');
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(fieldOf(core, 'token.password').text, isEmpty);
    expect(await typedOnIn(core, 'token.password', _password), _password);
  });

  formTest('another refusal keeps the form with the server\'s words, at the name when it is about it', (core) async {
    await openApp(core, '/house', me: member());
    for (final (code, note) in [('too_many_tokens', 'note.token.create'), ('invalid_name', 'note.field.token.name')]) {
      core.server.handlers[_create] = (_) => refusal(409, code);
      await type(core);
      await press(core, 'button.token.create');
      expect(find.descendant(of: byId(note), matching: find.text('Server words.')), findsOneWidget);
      expect(fieldOf(core, 'token.name').text, ' Pantry ');
    }
  });

  group('the life of the token:', () {
    /// Opens House with a new token on screen, and gives back the controller that holds it.
    Future<TextEditingController> shown(Core core) async {
      core.server.handlers[_create] = (_) => _created();
      await type(core);
      await press(core, 'button.token.create');
      final holder = fieldOf(core, 'token.secret');
      expect(holder.text, _secret);
      return holder;
    }

    formTest('"Done" empties it and brings back an empty form with the focus on its name', (core) async {
      final router = await openApp(core, '/house', me: member());
      final holder = await shown(core);
      expect(addressOf(router), '/house');
      saidIn(core.tester);
      await press(core, 'button.token.done');
      expect(holder.text, isEmpty);
      expectNowhere(core, _secret, address: addressOf(router));
      expectNowhere(core, _password, address: addressOf(router));
      expect(fieldOf(core, 'token.name').text, isEmpty);
      expect(core.tester.getSemantics(byId('field.token.name')), isSemantics(isFocused: true));
      await core.wait(const Duration(milliseconds: 100));
      expect(saidIn(core.tester), ['The token has been cleared from this screen.']);
    });

    formTest('leaving the screen empties it, and coming back shows the form', (core) async {
      final router = await openApp(core, '/house', me: member());
      final holder = await shown(core);
      router.go('/upcoming');
      await core.wait(const Duration(seconds: 1));
      expect(holder.text, isEmpty);
      expectNowhere(core, _secret, address: addressOf(router));
      router.go('/house');
      await core.wait(const Duration(seconds: 1));
      expect(byId('button.token.create'), findsOneWidget);
      expectNowhere(core, _secret, address: addressOf(router));
    });

    formTest('another member, or nobody, never sees it', (core) async {
      final router = await openApp(core, '/house', me: member());
      final holder = await shown(core);
      await another(core);
      expect(addressOf(router), '/house');
      expect(holder.text, isEmpty);
      expect(byId('button.token.create'), findsOneWidget);
      expectNowhere(core, _secret, address: addressOf(router));

      final second = await shown(core);
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      await core.done(core.session.refresh());
      await core.wait(const Duration(seconds: 1));
      expect(second.text, isEmpty);
      expect(byId('field.token.secret'), findsNothing);
      expectNowhere(core, _secret, address: addressOf(router));
    });

    formTest('a late answer for an earlier session shows nothing, and reads nothing', (core) async {
      await openApp(core, '/house', me: member());
      final held = Held();
      core.server.handlers[_create] = held.call;
      await type(core);
      await press(core, 'button.token.create');
      await another(core);
      final reads = core.server.count(_tokens);
      held.answer(_created());
      await core.wait(const Duration(milliseconds: 100));
      expect(byId('field.token.secret'), findsNothing);
      expect(saidIn(core.tester), isEmpty);
      expect(core.server.count(_tokens), reads);
      expectNowhere(core, _secret);
      expectNowhere(core, _password);
    });

    formTest('a late answer after the screen was left shows nothing', (core) async {
      final router = await openApp(core, '/house', me: member());
      final held = Held();
      core.server.handlers[_create] = held.call;
      await type(core);
      await press(core, 'button.token.create');
      router.go('/upcoming');
      await core.wait(const Duration(seconds: 1));
      held.answer(_created());
      await core.wait();
      router.go('/house');
      await core.wait(const Duration(seconds: 1));
      expect(byId('button.token.create'), findsOneWidget);
      expectNowhere(core, _secret);
    });
  });

  formTest('a report of what nobody expected holds neither the token nor the password', (core) async {
    await openApp(core, '/house', me: member());
    for (final (index, answer) in [
      // Answers that this build cannot read, with the secret in them, and one from a server that broke.
      () => json(201, {'secret': _secret, 'token': sent.token('Pantry')..remove('id')}),
      () => json(201, {
        'secret': [_secret, _password],
        'token': sent.token('Pantry'),
      }),
      () => ResponseBody.fromString(
        '{"secret": "$_secret", "password": "$_password"',
        201,
        headers: {
          'content-type': ['application/json'],
        },
      ),
      () => json(500, {'code': 'internal', 'message': '$_secret $_password'}),
    ].indexed) {
      core.server.handlers[_create] = (_) => answer();
      await type(core);
      console.clear();
      await press(core, 'button.token.create');
      expect(console.where((line) => line.startsWith('[write]')), hasLength(1), reason: '$index');
      expect(console.join('\n'), isNot(anyOf(contains(_secret), contains(_password), contains('Pantry'))));
      expect(find.text('That did not work. Try again in a moment.'), findsOneWidget);
      expect(core.tester.takeException(), isNull);
      fieldOf(core, 'token.password').clear();
      expectNowhere(core, _secret);
      expectNowhere(core, _password);
    }
  });
}
