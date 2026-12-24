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
}
