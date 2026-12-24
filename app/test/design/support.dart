import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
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

/// Fails where the words of two texts cover each other, where words stand out of their own box or of the face that
/// holds them, and where they leave the window at the side. [within] limits it to a part of the screen.
void expectWordsApart(WidgetTester tester, {Finder? within}) {
  final all = find.byType(RichText);
  final words = <(String, Rect)>[];
  final problems = <String>[];
  final window = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  for (final element in (within == null ? all : find.descendant(of: within, matching: all)).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final text = paragraph.text.toPlainText();
    Rect onScreen(RenderBox box) => MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    Rect? holder(Type type) {
      Rect? found;
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget.runtimeType == type) {
          final widget = ancestor.widget;
          // A key that is held down stands lower than its box.
          found = onScreen(ancestor.renderObject! as RenderBox).shift(widget is Face ? widget.look.shift : Offset.zero);
        }
        return found == null;
      });
      return found;
    }

    final own = holder(ArcadeText);
    final face = holder(Face);
    // The part of a list or a dialog that shows. The page itself counts whole.
    final views = <Rect>[];
    element.visitAncestorElements((ancestor) {
      if (ancestor.widget is Scrollable) views.add(onScreen(ancestor.renderObject! as RenderBox));
      return true;
    });
    if (within == null && views.isNotEmpty) views.removeLast();
    // Each word, from the top of its capitals to the foot of the letters that hang.
    final size = paragraph.textScaler.scale(paragraph.text.style!.fontSize!);
    final baseline = paragraph.getDryBaseline(paragraph.constraints, TextBaseline.alphabetic)!;
    final pitch = (size * paragraph.text.style!.height!).roundToDouble();
    bool hangs(String word) => word.contains(RegExp('[gjpqyç,;(]'));
    final inks = [
      for (final word in RegExp(r'\S+').allMatches(text))
        for (final box in paragraph.getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end)))
          MatrixUtils.transformRect(
            paragraph.getTransformTo(null),
            Rect.fromLTRB(
              box.left,
              baseline + ((box.top + box.bottom) / 2 / pitch).floor() * pitch - size * 0.72,
              box.right - (paragraph.text.style!.letterSpacing ?? 0),
              baseline + ((box.top + box.bottom) / 2 / pitch).floor() * pitch + size * (hangs(word[0]!) ? 0.2 : 0),
            ),
          ),
    ];
    inks.removeWhere((ink) => views.any((view) => !view.contains(ink.topLeft) || !view.contains(ink.bottomRight)));
    for (final ink in inks) {
      bool out(Rect holder, double slack) =>
          ink.top < holder.top - slack ||
          ink.bottom > holder.bottom + slack ||
          ink.left < holder.left - 1 ||
          ink.right > holder.right + 1;
      // The letters of a heading may hang a little below their line, as in the CSS: its lines are that close.
      if (own != null && out(own, size * 0.2)) problems.add('"$text" $ink stands out of its box $own');
      if (face != null && out(face, 0)) problems.add('"$text" $ink stands out of its face $face');
      if (ink.left < 0 || ink.right > window) problems.add('"$text" $ink leaves the window');
      for (final (other, place) in words) {
        final both = place.intersect(ink);
        if (both.width > 1 && both.height > 1) problems.add('"$text" $ink covers "$other" $place');
      }
    }
    words.addAll([for (final ink in inks) (text, ink)]);
  }
  expect(words, isNotEmpty);
  expect(problems, isEmpty);
}

final frenchDate = DateWords(
  dayFirst: true,
  placeholder: 'jj/mm/aaaa',
  choose: 'Choisir une date',
  previousMonth: 'Mois précédent',
  nextMonth: 'Mois suivant',
  today: 'Aujourd’hui',
  clear: 'Effacer',
  cancel: 'Annuler',
  weekdays: const ['lu', 'ma', 'me', 'je', 've', 'sa', 'di'],
  monthYear: (day) => 'Mois ${day.substring(0, 7)}',
  longDay: (day) => 'Jour $day',
);

final frenchTime = TimeWords(
  is12Hour: true,
  placeholder: 'hh:mm AM',
  choose: 'Choisir une heure',
  hour: 'Heure',
  minute: 'Minute',
  set: 'Valider',
  clear: 'Effacer',
  cancel: 'Annuler',
  show: (time) {
    final hour = int.parse(time.substring(0, 2));
    return '${(hour + 11) % 12 + 1}${time.substring(2)} ${hour < 12 ? 'AM' : 'PM'}';
  },
);
