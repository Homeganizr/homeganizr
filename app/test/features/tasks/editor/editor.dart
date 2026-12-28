import 'package:flutter/widgets.dart' show EditableText, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/features/tasks/editor/places_field.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../support.dart';
import '../entries.dart' as sent;

const today = '2026-12-02';
const taskId = '5a0e5f1e-0000-4000-8000-000000000001';
const readTask = 'GET /api/v1/tasks/$taskId';
const putTask = 'PUT /api/v1/tasks/$taskId';
const deleteTask = 'DELETE /api/v1/tasks/$taskId';
const postTask = 'POST /api/v1/tasks';
const readNow = 'GET /api/v1/now';
const readMembers = 'GET /api/v1/members';
const readPlaces = 'GET /api/v1/places';
const previewPlain = 'POST /api/v1/schedule/preview';

/// The whole editor of a computer is in the window: a test does not scroll.
const tall = Size(1280, 2600);
const tallPhone = Size(375, 3600);

const places = [
  {'id': 'home', 'name': 'Home'},
  {'id': 'kitchen', 'name': 'Kitchen', 'parent_id': 'home'},
  {'id': 'sink', 'name': 'Under the sink', 'parent_id': 'kitchen'},
  {'id': 'garage', 'name': 'Garage', 'parent_id': 'home'},
];
const members = [
  {'id': 'sam', 'name': 'Sam', 'colour': 'cyan', 'owner': true},
  {'id': 'alex', 'name': 'Alex', 'colour': 'yellow', 'owner': false},
];

Map<String, Object?> saved({bool paused = false, String? showsFrom}) => {
  'id': taskId,
  'title': 'Mow',
  'schedule': sent.oneOff,
  'miss_policy': 'staysUntilHandled',
  'paused': paused,
  'places': const <Object?>[],
  'steps': const <Object?>[],
  'items': const <Object?>[],
  'shows_on_now_from': ?showsFrom,
};

/// The screen of the editor with a server that knows the household. [task] is what the server has.
extension Editor on Core {
  Future<GoRouter> openEditor({
    Map<String, Object?>? task,
    String from = '/house',
    String language = 'en',
    String? id,
  }) async {
    server.handlers.addAll({
      readNow: (_) => json(200, sent.now()),
      readMembers: (_) => json(200, members),
      readPlaces: (_) => json(200, places),
      previewPlain: (_) => json(200, sent.preview('In plain words.')),
      if (task != null) readTask: (_) => json(200, task),
      ...server.handlers,
    });
    final router = await openApp(this, from, me: member(language: language));
    openAt(router, id ?? (task == null ? 'new' : taskId), from: from);
    // The lists, then the words that depend on them.
    await wait();
    await settle();
    return router;
  }

  void openAt(GoRouter router, String task, {required String from}) =>
      router.go('/tasks/$task', extra: EditorOrigin(from).toExtra());

  Finder field(String id) => find.descendant(of: byId('field.$id'), matching: find.byType(EditableText));
  String typed(String id) => tester.widget<EditableText>(field(id)).controller.text;
  bool hasFocus(String id) => tester.widget<EditableText>(field(id)).focusNode.hasFocus;

  /// Lets requests that follow each other arrive.
  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      await wait();
    }
  }

  /// Until a read has stopped trying again.
  Future<void> giveUp() async {
    for (var i = 0; i < 10; i++) {
      await wait(const Duration(seconds: 5));
    }
  }

  Future<void> type(String id, String text) async {
    await tester.enterText(field(id), text);
    await wait();
  }

  /// The key that opens the place choice has the focus.
  bool get placeHasFocus => tester.widget<PlacesField>(find.byType(PlacesField)).focusNode.hasFocus;

  Future<void> press(String id) async {
    await tester.tap(byId(id));
    await settle();
  }

  /// Presses again before the first press has shown anything.
  Future<void> pressTwice(String id) async {
    final at = tester.getCenter(byId(id));
    await tester.tapAt(at);
    await tester.tapAt(at);
    await settle();
  }

  Future<void> enter() async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();
  }

  String get heading => tester.getSemantics(byId('heading.page')).getSemanticsData().label;

  Finder words(String part, String text) => find.descendant(of: byId(part), matching: find.text(text));

  bool chosen(String id) {
    final flags = tester.getSemantics(byId(id)).getSemanticsData().flagsCollection;
    return flags.isChecked.toString().contains('isTrue') || flags.isToggled.toString().contains('isTrue');
  }

  /// The body of the last request of this kind.
  Map<String, Object?> body(String request) =>
      bodyOf(server.sent.lastWhere((r) => '${r.method} ${r.path}' == request))! as Map<String, Object?>;
}
