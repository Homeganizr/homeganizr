import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/core/query/paged_query.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/shell.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../features/support.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> show(Core core, Answer<Object> answer, {VoidCallback? tryAgain}) async {
    final again = tryAgain ?? () {};
    await core.tester.pumpWidget(
      UncontrolledProviderScope(
        container: core.container,
        child: MaterialApp(
          theme: arcadeTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Column(
            children: [
              ReadFailedNote(id: 'things', answer: answer, failed: 'Not read.', tryAgain: again),
              if (answer.data case final data?)
                Text('$data')
              else
                NotRead(id: 'things', answer: answer, loading: 'Reading…', failed: 'Not read.', tryAgain: again),
            ],
          ),
        ),
      ),
    );
    await core.wait();
  }

  Finder inNote(String text) => find.descendant(of: byId('note.things'), matching: find.text(text));

  screenTest('loading, failed, the content, and the content with a later failure above it', (core) async {
    await show(core, const Answer(reading: true));
    expect(byId('loading.things'), findsOneWidget);
    expect(byId('note.things'), findsOneWidget);

    var pressed = 0;
    await show(core, const Answer(failure: 'lost'), tryAgain: () => pressed++);
    expect(find.text('Not read.'), findsOneWidget);
    expect(inNote('Not read.'), findsNothing);
    await tabTo(core.tester, 'button.things.retry');
    await core.tester.tap(byId('button.things.retry'));
    expect(pressed, 1);

    // The key is busy: it keeps the focus and does nothing.
    await show(core, const Answer(failure: 'lost', reading: true), tryAgain: () => pressed++);
    expect(isFocused(core.tester, 'button.things.retry'), isTrue);
    await core.tester.tap(byId('button.things.retry'));
    expect(pressed, 1);

    await show(core, const Answer(data: 'The list'));
    expect(find.text('The list'), findsOneWidget);
    expect(byId('button.things.retry'), findsNothing);

    await show(
      core,
      const Answer(data: 'The list', failure: 'lost'),
      tryAgain: () => pressed++,
    );
    expect(find.text('The list'), findsOneWidget);
    expect(inNote('Not read.'), findsOneWidget);
    await core.tester.tap(byId('button.things.retry'));
    expect(pressed, 2);
  });

  screenTest("the server's words stand in the place of the general ones, in their own language only", (core) async {
    final failure = ServerMessage(RequestOptions(), text: 'The server rests.', status: 503);
    final language = core.container.read(currentLanguageProvider);
    await show(core, Answer(failure: failure, failedIn: language));
    expect(find.text('The server rests.'), findsOneWidget);
    await show(core, Answer(data: 'The list', failure: failure, failedIn: language));
    expect(inNote('The server rests.'), findsOneWidget);
    await show(core, Answer(data: 'The list', failure: failure, failedIn: const Locale('es')));
    expect(inNote('Not read.'), findsOneWidget);
  });
}
