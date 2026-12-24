import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('its key shows and hides it, and a request hides it again and locks it', (tester) async {
    final password = TextEditingController(text: 'correct horse');
    addTearDown(password.dispose);
    Future<void> show({required bool busy}) => pumpDesign(
      tester,
      PasswordField(
        label: 'Password',
        words: (show: 'Show', hide: 'Hide', showName: 'Show password', hideName: 'Hide password'),
        controller: password,
        busy: busy,
      ),
    );
    EditableText field() => tester.widget(find.byType(EditableText));
    final key = byId('button.password.show');

    await show(busy: false);
    expect(field().obscureText, isTrue);
    await tester.tap(key);
    await tester.pump();
    expect(field().obscureText, isFalse);
    expect(tester.getSemantics(key), isSemantics(label: 'Hide password'));

    await show(busy: true);
    expect(field().obscureText, isTrue);
    expect(field().readOnly, isTrue);
  });

  testWidgets('a keyboard learns nothing of it, hidden or shown, and a password manager still knows the field', (
    tester,
  ) async {
    final password = TextEditingController();
    addTearDown(password.dispose);
    await pumpDesign(
      tester,
      PasswordGroup(
        child: PasswordField(
          label: 'Password',
          words: (show: 'Show', hide: 'Hide', showName: 'Show password', hideName: 'Hide password'),
          controller: password,
        ),
      ),
    );
    for (final shown in [false, true]) {
      if (shown) await tester.tap(byId('button.password.show'));
      await tester.pump();
      await tester.showKeyboard(find.byType(EditableText));
      final told = tester.testTextInput.setClientArgs!;
      expect(told['obscureText'], !shown);
      expect(told['enableSuggestions'], isFalse);
      expect(told['autocorrect'], isFalse);
      expect(told['enableIMEPersonalizedLearning'], isFalse);
      expect(told['smartQuotesType'], '${SmartQuotesType.disabled.index}');
      expect(told['smartDashesType'], '${SmartDashesType.disabled.index}');
      expect((told['autofill'] as Map<String, Object?>)['hints'], ['password']);
      if (!shown) expect(told['fields'], hasLength(1));
    }
  });

  testWidgets('Android is told while a password can be read, once for two of them', (tester) async {
    final told = <Object?>[];
    const phone = MethodChannel('homeganizr/secret');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, (call) async => told.add(call.arguments));
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, null));
    final texts = [TextEditingController(), TextEditingController()];
    for (final text in texts) {
      addTearDown(text.dispose);
    }
    Widget field(int at, {bool busy = false}) => PasswordField(
      id: 'p$at',
      label: 'Password $at',
      words: (show: 'Show', hide: 'Hide', showName: 'Show password', hideName: 'Hide password'),
      controller: texts[at],
      busy: busy,
    );
    await pumpDesign(tester, Column(children: [field(0), field(1)]));
    expect(told, isEmpty);
    await tester.tap(byId('button.p0.show'));
    await tester.tap(byId('button.p1.show'));
    await tester.pump();
    expect(told, [true]);
    await pumpDesign(tester, Column(children: [field(0, busy: true), field(1)]));
    expect(told, [true]);
    await tester.pumpWidget(const SizedBox());
    expect(told, [true, false]);
  });
}
