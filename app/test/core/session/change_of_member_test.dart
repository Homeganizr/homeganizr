import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../features/support.dart';

void main() {
  setUpAll(loadFonts);

  screenTest('another member takes over: the screens, dialogs and answers of the first go, and the address stays', (
    core,
  ) async {
    core.server.handlers['GET /api/v1/places'] = (_) => json(200, [
      {'id': 'p1', 'name': 'Room of Sam'},
    ]);
    final router = await openApp(core, '/house', me: member());
    core.show(householdPlacesProvider);
    await core.wait();
    expect(core.container.read(householdPlacesProvider).data, isNotNull);
    final tester = core.tester;
    // The state of the frame stands for everything below it: the forms, the controllers, the scroll.
    final frame = tester.state(find.byType(ShellPage));
    unawaited(
      showArcadeDialog<void>(
        frame.context,
        // A request of it is on its way: then it does not close by itself when the screen below it goes.
        canClose: () => false,
        builder: (_) => const ArcadeDialog(id: 'mine', barLabel: 'Bar', title: 'Of Sam'),
      ),
    );
    await core.wait(const Duration(seconds: 1));
    expect(find.text('Of Sam'), findsOneWidget);

    core.server.handlers['GET /api/v1/places'] = Held().call;
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    await core.wait();

    expect(core.state.me!.member.id, 'alex');
    expect(addressOf(router), '/house');
    expect(find.text('Of Sam'), findsNothing);
    expect(frame.mounted, isFalse);
    expect(find.byType(ShellPage), findsOneWidget);
    expect(core.container.read(householdPlacesProvider).data, isNull);
  });

  screenTest('a newer copy of the same member keeps the screen', (core) async {
    await openApp(core, '/house', me: member());
    final frame = core.tester.state(find.byType(ShellPage));
    core.socket.say('me.updated', {'me': member(version: 2, language: 'fr')});
    await core.wait();
    expect(frame.mounted, isTrue);
  });
}
