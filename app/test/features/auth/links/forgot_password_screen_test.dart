import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/auth/typed_email.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../../support.dart';

const _ask = 'POST /api/v1/password-reset-requests';

void main() {
  setUpAll(loadFonts);

  late final key = byId('button.submit');
  EditableText field(Core core) => core.tester.widget(find.byType(EditableText));

  screenTest('it starts with the email typed at sign-in, and sends once for two presses', (core) async {
    final router = await openApp(core, '/signin');
    await core.tester.enterText(find.byType(TextField).first, ' sam@example.test ');
    await core.tester.ensureVisible(byId('link.forgot'));
    await core.tester.tap(byId('link.forgot'));
    await core.wait();
    expect(addressOf(router), '/forgot-password');
    expect(field(core).controller.text, 'sam@example.test');

    final held = Held();
    core.server.handlers[_ask] = held.call;
    await core.tester.tap(key);
    await core.tester.tap(key);
    await core.wait();
    expect(core.server.count(_ask), 1);
    expect(jsonDecode(core.server.sent.last.data as String), {'email': 'sam@example.test'});
    held.answer(json(202, null));
    await core.wait();
    expect(find.textContaining('If that email has an account'), findsOneWidget);
    expect(core.tester.getSemantics(byId('heading.page')), isSemantics(isFocused: true));

    await core.tester.tap(byId('button.again'));
    await core.wait();
    expect(field(core).controller.text, 'sam@example.test');
  });

  screenTest('empty: a note and no request. A refusal: the server\'s words. A failure: a plain line', (core) async {
    await openApp(core, '/forgot-password');
    await core.tester.tap(key);
    await core.wait();
    expect(find.textContaining('so we know where to send'), findsOneWidget);
    expect(core.tester.getSemantics(byId('field.email')), isSemantics(isFocused: true));
    expect(core.server.count(_ask), 0);

    core.container.read(typedEmailProvider.notifier).keep('unused');
    await core.tester.enterText(find.byType(TextField), 'sam');
    core.server.handlers[_ask] = (_) => refusal(422, 'invalid_email');
    await core.tester.tap(key);
    await core.wait();
    expect(find.text('Server words.'), findsOneWidget);
    core.server.handlers[_ask] = (_) => refusal(503, 'unavailable');
    await core.tester.tap(key);
    await core.wait();
    expect(find.textContaining('Try again in a moment.'), findsOneWidget);
  });

  screenTest('a member goes to Now', (core) async {
    final router = await openApp(core, '/forgot-password', me: member());
    expect(addressOf(router), '/now');
  });
}
