import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

const colors = ArcadeColors();

/// Shows [child] in the app's theme, in a window of [size].
Future<void> pumpDesign(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(800, 600),
  double textScale = 1,
  bool reducedMotion = false,
  bool scrolls = false,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final content = scrolls ? SingleChildScrollView(child: child) : Center(child: child);
  await tester.pumpWidget(
    MaterialApp(
      theme: arcadeTheme(),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale), disableAnimations: reducedMotion),
        child: Scaffold(body: PageGrid(child: content)),
      ),
    ),
  );
}

/// The design's own fonts. Without them a test measures square letters.
Future<void> loadFonts() async {
  const files = {
    'Bungee': ['bungee-latin-400'],
    'Silkscreen': ['silkscreen-latin-400', 'silkscreen-latin-700'],
    'Atkinson Hyperlegible': ['atkinson-hyperlegible-latin-400', 'atkinson-hyperlegible-latin-700'],
    'Atkinson Hyperlegible Ext': ['atkinson-hyperlegible-latin-ext-400', 'atkinson-hyperlegible-latin-ext-700'],
  };
  for (final MapEntry(key: family, value: names) in files.entries) {
    final loader = FontLoader(family);
    for (final name in names) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$name-normal.ttf').readAsBytesSync())));
    }
    await loader.load();
  }
}

/// The look of the first [Face] inside [finder]: where it is on its way to.
FaceLook lookOf(WidgetTester tester, Finder finder) =>
    tester.widget<Face>(find.descendant(of: finder, matching: find.byType(Face), matchRoot: true).first).look;

/// The shadows that are painted now, in the middle of a movement too.
List<CssShadow> paintedShadows(WidgetTester tester, Finder finder) => _painter(tester, finder).look.shadows;

/// Where the first [Face] inside [finder] stands now, in the middle of a movement too.
Offset paintedShift(WidgetTester tester, Finder finder) {
  final face = find.descendant(of: finder, matching: find.byType(Face), matchRoot: true).first;
  final moved = find.descendant(of: face, matching: find.byType(Transform)).first;
  final place = tester.widget<Transform>(moved).transform.getTranslation();
  return Offset(place.x, place.y);
}

bool hasRing(WidgetTester tester, Finder finder) => find
    .descendant(of: finder, matching: find.byType(CustomPaint), matchRoot: true)
    .evaluate()
    .map((element) => (element.widget as CustomPaint).painter)
    .whereType<FacePainter>()
    .any((painter) => painter.ring != null);

FacePainter _painter(WidgetTester tester, Finder finder) => find
    .descendant(of: finder, matching: find.byType(CustomPaint), matchRoot: true)
    .evaluate()
    .map((element) => (element.widget as CustomPaint).painter)
    .whereType<FacePainter>()
    .first;

/// The part of the screen with this semantic identifier.
Finder byId(String id) => find.bySemanticsIdentifier(id);

Future<TestGesture> mouseAt(WidgetTester tester, Offset at) async {
  final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
  await mouse.addPointer(location: at);
  addTearDown(mouse.removePointer);
  await tester.pump();
  return mouse;
}

Future<void> tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}
