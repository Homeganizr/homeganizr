import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/app.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/server/server_record.dart';

import '../core/support.dart';
import '../design/support.dart' show byId, tab;

export '../core/support.dart';
export '../design/support.dart' show byId, colors, expectWordsApart, hasRing, loadFonts, lookOf, tab;

/// The phone and the computer that the design is drawn for.
const phone = Size(375, 812);
const computer = Size(1280, 800);

/// A test of a screen inside the whole app: its theme, texts, routes and frame. Call [openApp] in [body].
void screenTest(
  String name,
  Future<void> Function(Core core) body, {
  Size size = computer,
  List<Override> overrides = const [],
  ServerRecord Function()? record,
}) => coreTest(
  name,
  (core) async {
    core.tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(core.tester.view.reset);
    await body(core);
    // The screen lets go of its queries and timers before the test counts what is left.
    await core.tester.pumpWidget(const SizedBox());
    await core.wait();
  },
  overrides: overrides,
  record: record,
);

/// Opens the app at [path] with [me] signed in, or with nobody, and the live connection open.
Future<GoRouter> openApp(Core core, String path, {Map<String, Object?>? me}) async {
  core.server.handlers['GET /api/v1/me'] ??= (_) => me == null ? notSignedIn() : json(200, me);
  final router = core.container.read(routerProvider)..go(path);
  await core.tester.pumpWidget(UncontrolledProviderScope(container: core.container, child: const HomeganizrApp()));
  await core.wait();
  if (me != null) core.socket.hello();
  await core.wait();
  return router;
}

/// The address on screen.
String addressOf(GoRouter router) => router.routerDelegate.currentConfiguration.uri.toString();

/// The labels of the links inside [part], in the order of a screen reader.
List<String> linksIn(WidgetTester tester, Finder part) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.flagsCollection.isLink) labels.add(data.label);
    for (final child in node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)) {
      visit(child);
    }
  }

  visit(tester.getSemantics(part));
  return labels;
}

/// Whether a screen reader finds the focus on the control [id].
bool isFocused(WidgetTester tester, String id) =>
    tester.getSemantics(byId(id)).getSemanticsData().flagsCollection.isFocused == Tristate.isTrue;

/// Goes to the control [id] with the Tab key.
Future<void> tabTo(WidgetTester tester, String id) async {
  for (var stops = 0; stops < 80; stops++) {
    if (isFocused(tester, id)) return;
    await tab(tester);
  }
  fail('the Tab key does not reach $id');
}

/// What a screen reader was told with `announce` since the last call.
List<String> saidIn(WidgetTester tester) => [for (final one in tester.takeAnnouncements()) one.message];

/// What a request brought, as the server reads it.
Object? bodyOf(RequestOptions request) => switch (request.data) {
  final String text => jsonDecode(text),
  final data => jsonDecode(jsonEncode(data)),
};
