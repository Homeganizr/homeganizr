import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Finder _editor(String id) => find.descendant(of: byId('field.$id'), matching: find.byType(EditableText));

/// Types [password] and waits: the field's undo takes the text up after a pause.
Future<void> typePassword(Core core, String id, String password) async {
  await core.tester.enterText(_editor(id), password);
  await core.wait(const Duration(seconds: 1));
}

/// Waits, focuses the password field [id] and undoes, as a person who comes later at the same browser would. Gives back
/// what the field holds then.
Future<String> undoneIn(Core core, String id) async {
  await core.wait(const Duration(seconds: 1));
  await core.tester.showKeyboard(_editor(id));
  await core.wait();
  Actions.invoke(FocusManager.instance.primaryFocus!.context!, const UndoTextIntent(SelectionChangedCause.keyboard));
  await core.wait(const Duration(seconds: 1));
  return core.tester.widget<EditableText>(_editor(id)).controller.text;
}

/// What the field [id] holds after [text] is typed on the keyboard, without a press on the field first.
Future<String> typedOnIn(Core core, String id, String text) async {
  core.tester.testTextInput.enterText(text);
  await core.wait();
  return core.tester.widget<EditableText>(_editor(id)).controller.text;
}

/// Whether the keyboard of a phone may learn what is typed in the field [id].
Future<bool> isLearnedFrom(Core core, String id) async {
  await core.tester.showKeyboard(_editor(id));
  return core.tester.testTextInput.setClientArgs!['enableIMEPersonalizedLearning']! as bool;
}
