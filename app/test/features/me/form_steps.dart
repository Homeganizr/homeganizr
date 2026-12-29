import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

/// The steps that the tests of the forms on Me share.
Finder _editor(String id) => find.descendant(of: byId('field.$id'), matching: find.byType(EditableText));

String typedIn(Core core, String id) => core.tester.widget<EditableText>(_editor(id)).controller.text;

Future<void> typeIn(Core core, String id, String text) async {
  await core.tester.enterText(_editor(id), text);
  // The page scrolls to the field.
  await core.wait(const Duration(seconds: 1));
}

/// Presses the control [id], [times] times before the next frame.
Future<void> press(Core core, String id, {int times = 1}) async {
  await core.tester.ensureVisible(byId(id));
  await core.wait(const Duration(seconds: 1));
  for (var i = 0; i < times; i++) {
    await core.tester.tap(byId(id));
  }
  await core.wait();
}

/// Sends the form by Enter in the field [id].
Future<void> enterIn(Core core, String id) async {
  await core.tester.showKeyboard(_editor(id));
  await core.tester.testTextInput.receiveAction(TextInputAction.go);
  await core.wait();
}

bool isBusy(Core core, String id) =>
    core.tester.widget<ArcadeButton>(find.byWidgetPredicate((w) => w is ArcadeButton && w.id == id)).busy;

/// The body of the last request with [method].
Object? lastBody(Core core, String method) => bodyOf(core.server.sent.lastWhere((request) => request.method == method));

Finder inPart(String id, Pattern text) => find.descendant(of: byId(id), matching: find.textContaining(text));
