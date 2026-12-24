import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/support.dart';
import '../features/things/places/entries.dart' show house, listPlaces;

void main() {
  setUpAll(loadFonts);

  screenTest('Android still knows that the app wants the way back after a dialog has closed', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    final told = <bool>[];
    final messenger = core.tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') told.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    core.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await openApp(core, '/things/items/new?place=garage', me: member());
    expect(told.last, isTrue);
    await core.tester.tap(byId('button.item.place'));
    await core.wait();
    expect(told.last, isTrue);
    await core.tester.binding.handlePopRoute();
    await core.wait();
    expect(byId('dialog.picker'), findsNothing);
    expect(told.last, isTrue);
  }, size: phone);
}
