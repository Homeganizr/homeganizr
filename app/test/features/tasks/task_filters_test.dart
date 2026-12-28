import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/routing/screen_route.dart';
import 'package:homeganizr/features/tasks/task_filters.dart';
import 'package:homeganizr/shell/shell.dart';

import '../browser.dart';
import '../support.dart';
import 'household.dart';

TaskPlace _in(String room) => TaskPlace(id: 'a place in $room', name: 'A place', roomId: room);

final _tasks = [
  ('mow', sam, <TaskPlace>[]),
  ('cook', alex, [_in(kitchen)]),
  ('sweep', null, [_in(garage)]),
];

/// A list with the filter on it, as Now, Upcoming and All tasks have one.
Widget _list(BuildContext context, GoRouterState state) => ShellPage(
  child: TaskFilters(
    builder: (context, filters) {
      final shown = [
        for (final (title, who, places) in _tasks)
          if (filters.matches(assignee: who, places: places)) title,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShellHead('A list'),
          FilterPanel(filters, label: 'Filter tasks'),
          if (shown.isEmpty) EmptyByFilter(filters, title: 'Nothing here', text: 'Nothing matches.'),
          for (final title in shown) Text(title),
        ],
      );
    },
  ),
);

void _listTest(String name, Future<void> Function(Core core) body, {Size size = computer}) => screenTest(
  name,
  body,
  size: size,
  overrides: [
    routerProvider.overrideWith((ref) {
      final router = GoRouter(
        initialLocation: '/now',
        routes: [
          for (final path in ['/now', '/tasks']) screenRoute(path, _list),
        ],
      );
      ref.onDispose(router.dispose);
      return router;
    }),
  ],
);

void main() {
  setUpAll(loadFonts);

  String shown() => [
    for (final (title, _, _) in _tasks)
      if (find.text(title).evaluate().isNotEmpty) title,
  ].join(' ');
  List<String> keysOf(WidgetTester tester, String group) {
    final labels = <String>[];
    tester.getSemantics(byId('choice.$group')).visitChildren((node) {
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.flagsCollection.isInMutuallyExclusiveGroup) labels.add(data.label);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(node);
      return true;
    });
    return labels;
  }

  bool chosen(WidgetTester tester, String key) =>
      tester.getSemantics(byId('choice.$key')).getSemanticsData().flagsCollection.isChecked == ui.CheckedState.isTrue;

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    _listTest('it has the household\'s people and rooms, on the $name', size: size, (core) async {
      final me = household(core);
      await openApp(core, '/now', me: me);
      expect(keysOf(core.tester, 'who'), ['Everyone', 'Mine', 'Alex', 'Robin', "Nobody's"]);
      expect(keysOf(core.tester, 'room'), ['Any room', 'Kitchen', 'Garage']);
      final panel = core.tester.getSemantics(byId('filters')).getSemanticsData();
      expect((panel.role, panel.label), (SemanticsRole.form, 'Filter tasks'));
      final beside = core.tester.getTopLeft(byId('choice.who')).dy == core.tester.getTopLeft(byId('choice.room')).dy;
      expect(beside, size == computer);
      expectWordsApart(core.tester, within: byId('filters'));
    });
  }

  _listTest('without rooms there is no Room, and while nothing is read Who has its own keys', (core) async {
    core.server.handlers[membersRead] = Held().call;
    final me = household(core, places: [everywhere.first]);
    await openApp(core, '/now', me: me);
    expect(keysOf(core.tester, 'who'), ['Everyone', 'Mine', "Nobody's"]);
    expect(byId('choice.room'), findsNothing);
  });

  _listTest('each choice is one entry in the history, and Back undoes one', (core) async {
    final browser = FakeBrowser(core);
    final router = await openApp(core, '/now', me: household(core));
    await core.tester.tap(byId('choice.who.me'));
    await core.wait();
    expect((addressOf(router), shown()), ('/now?who=me', 'mow'));
    await core.tester.tap(byId('choice.who.$alex'));
    // The second press of a double click, before anything is drawn, adds nothing.
    await core.tester.tap(byId('choice.who.$alex'));
    await core.wait();
    await core.tester.tap(byId('choice.room.$kitchen'));
    await core.wait();
    expect(shown(), 'cook');
    expect(browser.addresses, ['/now', '/now?who=me', '/now?who=$alex', '/now?who=$alex&room=$kitchen']);
    await browser.back();
    await browser.back();
    expect((addressOf(router), shown()), ('/now?who=me', 'mow'));
    expect(chosen(core.tester, 'who.me'), isTrue);
  });

  _listTest('an address that cannot be is replaced by what it means, and the rest of it stays', (core) async {
    final browser = FakeBrowser(core);
    final router = await openApp(core, '/tasks?who=$sam&room=cellar&q=bins', me: household(core));
    expect(addressOf(router), '/tasks?q=bins&who=me');
    expect(browser.addresses, ['/tasks?q=bins&who=me']);
  });

  _listTest('someone who left is dropped only once the list was read without a failure', (core) async {
    final me = household(core);
    core.server.handlers[membersRead] = (_) => refusal(503, 'upgrading');
    final router = await openApp(core, '/now?who=$gone', me: me);
    expect((addressOf(router), shown()), ('/now?who=$gone', ''));
    final held = Held();
    core.server.handlers[membersRead] = held.call;
    core.socket.say('members.changed');
    await core.wait(const Duration(seconds: 5));
    expect(addressOf(router), '/now?who=$gone');
    while (held.waiting > 0) {
      held.answer(json(200, everybody));
    }
    await core.wait();
    expect((addressOf(router), shown()), ('/now', 'mow cook sweep'));
  });

  _listTest('a list that is being read again drops nobody: a new member may be missing from it', (core) async {
    final router = await openApp(core, '/now', me: household(core));
    final held = Held();
    core.server.handlers[membersRead] = held.call;
    core.socket.say('members.changed');
    await core.wait(const Duration(seconds: 1));
    router.go('/now?who=$gone');
    await core.wait();
    expect(addressOf(router), '/now?who=$gone');
    held.answer(json(200, [...everybody, person(gone, 'New')]));
    await core.wait();
    expect(addressOf(router), '/now?who=$gone');
    expect(chosen(core.tester, 'who.$gone'), isTrue);
  });

  _listTest('Show everything clears both, says so, and the focus goes to Everyone', (core) async {
    final browser = FakeBrowser(core);
    final router = await openApp(core, '/now?who=me&room=$kitchen', me: household(core));
    expect(find.text('Nothing here'), findsOneWidget);
    core.tester.takeAnnouncements();
    await core.tester.tap(byId('button.filters.show-everything'));
    await core.wait();
    expect((addressOf(router), shown()), ('/now', 'mow cook sweep'));
    expect(core.tester.takeAnnouncements().map((said) => said.message), ['Filters cleared. Showing everything.']);
    await core.tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await core.wait();
    expect(addressOf(router), '/now?who=me');
    await browser.back();
    await browser.back();
    expect(addressOf(router), '/now?who=me&room=$kitchen');
  });

  _listTest('a long name keeps its key inside the phone, and is whole for a screen reader', size: phone, (core) async {
    const name = 'Bartholomew-Alexander Featherstonehaugh-Cholmondeley';
    await openApp(core, '/now', me: household(core, members: [...everybody, person(gone, name)]));
    expect(keysOf(core.tester, 'who'), contains(name));
    expect(core.tester.getSize(byId('choice.who.$gone')).width, lessThan(230));
  });
}
