import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/window.dart';

import '../agents_entries.dart' as sent;
import '../support.dart';

class _Page extends BrowserPage {
  _Page({this.canOpenTab = true});

  @override
  final bool canOpenTab;
  final opened = <String>[];

  @override
  bool openTab(String url) {
    opened.add(url);
    return true;
  }
}

const _link = '$homeOrigin/mcp-setup.md';

void main() {
  setUpAll(loadFonts);

  Future<List<String>> open(Core core, {bool clipboard = true}) async {
    final copied = <String>[];
    core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.setData') return null;
      if (!clipboard) throw PlatformException(code: 'copy_fail');
      copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      return null;
    });
    addTearDown(
      () => core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    core.server.handlers['GET /api/v1/agent-settings'] = (_) => json(200, sent.limits());
    core.server.handlers['GET /api/v1/agent-tokens'] = (_) => json(200, <Object?>[]);
    await openApp(core, '/me', me: member());
    await core.tester.ensureVisible(byId('button.agents.setup.copy'));
    await core.wait();
    return copied;
  }

  Future<void> press(Core core, String id) async {
    await core.tester.tap(byId(id));
    await core.wait();
  }

  final browser = _Page();
  for (final size in [phone, computer]) {
    screenTest(
      'the panel copies the link of the page and opens it, at ${size.width}',
      size: size,
      overrides: [browserPageProvider.overrideWithValue(browser)],
      (core) async {
        browser.opened.clear();
        final copied = await open(core);
        expect(find.textContaining('how to connect'), findsOneWidget);
        await press(core, 'button.agents.setup.copy');
        expect(copied, [_link]);
        expect(find.text('Link copied'), findsOneWidget);
        await press(core, 'link.agents.setup.open');
        expect(browser.opened, [_link]);
      },
    );
  }

  screenTest(
    'without a browser there is the key and no link to open, and a refused copy shows the address',
    overrides: [browserPageProvider.overrideWithValue(_Page(canOpenTab: false))],
    (core) async {
      await open(core, clipboard: false);
      expect(byId('link.agents.setup.open'), findsNothing);
      await press(core, 'button.agents.setup.copy');
      expect(find.textContaining(_link), findsOneWidget);
    },
  );
}
