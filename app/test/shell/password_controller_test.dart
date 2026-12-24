import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/password_controller.dart';

import '../design/support.dart';

void main() {
  final editor = find.byType(EditableText);

  testWidgets('a password that was cleared does not come back with undo, and the field can be typed in at once', (
    tester,
  ) async {
    final password = PasswordController();
    final node = FocusNode();
    addTearDown(password.dispose);
    addTearDown(node.dispose);
    await pumpDesign(
      tester,
      PageScroll(
        child: AutofillGroup(
          child: FreshPasswordField(
            controller: password,
            focusNode: node,
            builder: (node) => ArcadeTextInput(
              id: 'password',
              label: 'Password',
              password: true,
              controller: password,
              focusNode: node,
            ),
          ),
        ),
      ),
    );
    await tester.enterText(editor, 'a secret');
    await tester.pump(const Duration(seconds: 1));

    password.clear();
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump();
    }
    expect(node.hasFocus, isTrue);
    Actions.invoke(node.context!, const UndoTextIntent(SelectionChangedCause.keyboard));
    await tester.pump(const Duration(seconds: 1));
    expect(password.text, isEmpty);

    tester.testTextInput.enterText('another');
    await tester.pump();
    expect(password.text, 'another');
  });
}
