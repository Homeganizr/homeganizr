import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';
import 'agents_entries.dart' as sent;
import 'frame_entries.dart';

const _limits = 'GET /api/v1/agent-settings';

void main() {
  setUpAll(loadFonts);

  late final part = byId('section.agent-limits');
  late final retry = byId('button.agent-limits.retry');
  Finder inPart(String text) => find.descendant(of: part, matching: find.text(text));
  Finder toolSwitch(String name) => byId('toggle.agents.tool.$name');
  ArcadeToggle widgetOf(WidgetTester tester, Finder toggle) =>
      tester.widget(find.ancestor(of: toggle, matching: find.byType(ArcadeToggle)).first);

  Future<void> press(Core core, Finder what) async {
    await core.tester.ensureVisible(what);
    await core.wait();
    await core.tester.tap(what);
    await core.wait();
  }

  for (final size in [phone, computer]) {
    screenTest('the owner has a switch for all, and one for each tool in its group, at ${size.width}', size: size, (
      core,
    ) async {
      core.server.handlers[_limits] = (_) => json(200, sent.limits(off: ['delete_task']));
      await openApp(core, '/house', me: me());
      expect(core.tester.getSemantics(byId('toggle.agents')), isSemantics(isToggled: true, isEnabled: true));
      expect(toolSwitch('get_now'), findsNothing);
      await press(core, byId('button.agents.tools'));
      for (final group in ['READING', 'TASKS', 'THINGS', 'YOU']) {
        expect(inPart(group), findsOneWidget);
      }
      expect(core.tester.getSemantics(toolSwitch('get_now')), isSemantics(label: 'Read Now', isToggled: true));
      expect(core.tester.getSemantics(toolSwitch('delete_task')), isSemantics(isToggled: false, isEnabled: true));
      expect(find.text('get_now'), findsNothing);
      expectWordsApart(core.tester, within: part);
    });
  }

  screenTest('another member reads the same in words, without a switch', (core) async {
    core.server.handlers[_limits] = (_) => json(200, sent.limits(off: ['delete_task', 'delete_place']));
    await openApp(core, '/house', me: me(owner: false));
    expect(inPart('Agents can use the household.'), findsOneWidget);
    expect(
      inPart('Switched off: Delete a task and Delete a place. Only the owner of the household changes this.'),
      findsOneWidget,
    );
    await press(core, byId('button.agents.tools'));
    expect(inPart('ALLOWED'), findsNWidgets(5));
    expect(inPart('SWITCHED OFF'), findsNWidgets(2));
    expect(find.descendant(of: part, matching: find.byType(ArcadeToggle)), findsNothing);
  });

  screenTest('access off: a plain line, and the tool switches are dim but keep their state', (core) async {
    core.server.handlers[_limits] = (_) => json(200, sent.limits(enabled: false, off: ['delete_task']));
    await openApp(core, '/house', me: me());
    expect(inPart(_offLine), findsOneWidget);
    expect(find.descendant(of: byId('section.agents'), matching: find.text(_offLine)), findsOneWidget);
    await press(core, byId('button.agents.tools'));
    expect(core.tester.getSemantics(toolSwitch('get_now')), isSemantics(isToggled: true, isEnabled: true));
    expect(core.tester.getSemantics(toolSwitch('delete_task')), isSemantics(isToggled: false, isEnabled: true));
    expect(widgetOf(core.tester, toolSwitch('get_now')).dimmed, isTrue);
  });

  screenTest('a tool without a plain name shows its technical name', (core) async {
    core.server.handlers[_limits] = (_) => json(
      200,
      sent.limits(
        all: [
          {'name': 'feed_cat', 'group': 'things', 'changes': true},
        ],
      ),
    );
    await openApp(core, '/house', me: me());
    await press(core, byId('button.agents.tools'));
    expect(inPart('feed_cat'), findsOneWidget);
    expect(inPart('READING'), findsNothing);
  });

  screenTest('it follows the live event, and an older state never replaces a newer one', (core) async {
    core.server.handlers[_limits] = (_) => json(200, sent.limits(version: 5));
    await openApp(core, '/house', me: me());
    final reads = core.server.count(_limits);

    core.server.handlers[_limits] = (_) => json(200, sent.limits(enabled: false, version: 4));
    core.socket.say('agent_settings.changed');
    await core.wait();
    expect(core.server.count(_limits), reads + 1);
    expect(inPart(_offLine), findsNothing);

    core.server.handlers[_limits] = (_) => json(200, sent.limits(enabled: false, version: 6));
    core.socket.say('agent_settings.changed');
    await core.wait();
    expect(inPart(_offLine), findsOneWidget);
  });

  screenTest('a read that failed: "Try again" keeps the focus, two presses read once, and the part keeps the focus', (
    core,
  ) async {
    core.server.handlers[_limits] = (_) => refusal(403, 'no');
    await openApp(core, '/house', me: me());
    expect(inPart("The household's limits could not be loaded."), findsOneWidget);

    final held = Held();
    core.server.handlers[_limits] = held.call;
    final reads = core.server.count(_limits);
    await core.tester.ensureVisible(retry);
    await core.wait();
    await core.tester.tap(retry);
    await core.tester.tap(retry);
    await core.wait();
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(core.server.count(_limits), reads + 1);
    expect(core.tester.getSemantics(retry), isSemantics(isEnabled: false, isFocused: true));

    held.answer(json(200, sent.limits()));
    await core.wait();
    expect(byId('toggle.agents'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'what agents may do');
  });
}

const _offLine =
    'Agents cannot use the household right now. You can still make and revoke tokens; they work once agent access is '
    'switched on.';
