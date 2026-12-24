import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'frame_entries.dart';

void main() {
  setUpAll(loadFonts);

  bool isLit(Core core, String id) =>
      core.tester.getSemantics(byId(id)).flagsCollection.isChecked == CheckedState.isTrue;

  screenTest('the language and the time format in effect are lit, and follow another window', (core) async {
    await openApp(core, '/house', me: me());
    expect(isLit(core, 'choice.language.en'), isTrue);
    expect(isLit(core, 'choice.time-format.h12'), isTrue);
    expect(find.text('8:00 PM'), findsOneWidget);
    expect(find.text('20:00'), findsOneWidget);

    core.socket.say('me.updated', {'me': me(version: 2, language: 'fr', timeFormat: 'h24')});
    await core.wait();
    expect(isLit(core, 'choice.language.fr'), isTrue);
    expect(isLit(core, 'choice.time-format.h24'), isTrue);
    expect(find.text('Langue'), findsOneWidget);
  });
}
