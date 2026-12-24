import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/routing/screen_route.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/label/label_code.dart';
import 'package:homeganizr/features/things/label/label_pdf.dart';
import 'package:homeganizr/features/things/label/label_printer.dart';
import 'package:homeganizr/features/things/label/label_screen.dart';
import 'package:zxing2/qrcode.dart';

import '../../support.dart';

const _places = [
  {'id': 'home', 'name': 'Home'},
  {'id': 'garage', 'name': 'Garage', 'parent_id': 'home'},
  {'id': 'cupboard', 'name': 'Cupboard', 'parent_id': 'garage'},
];

class _Printer implements LabelPrinter {
  final printed = <String>[];
  final saved = <String>[];
  Rect? from;
  @override
  bool shares = false;
  bool fails = false;

  @override
  Future<void> print(Uint8List pdf, {required String fileName}) async {
    if (fails) throw StateError('no printer');
    printed.add(fileName);
  }

  @override
  Future<void> save(Uint8List pdf, {required String fileName, required Rect from}) async {
    saved.add(fileName);
    this.from = from;
  }

  int forgotten = 0;

  @override
  void forget() => forgotten += 1;
}

/// Draws the code as a camera would see it, and reads it.
String read(LabelCode code) {
  const scale = 4;
  final side = code.size * scale;
  final dots = Int32List(side * side)..fillRange(0, side * side, 0xFFFFFF);
  for (final at in code.dark) {
    // The standard's quiet zone.
    expect(at.dx >= 4 && at.dy >= 4 && at.dx < code.size - 4 && at.dy < code.size - 4, isTrue);
    for (var y = 0; y < scale; y++) {
      final from = (at.dy.toInt() * scale + y) * side + at.dx.toInt() * scale;
      dots.fillRange(from, from + scale, 0);
    }
  }
  final image = BinaryBitmap(HybridBinarizer(RGBLuminanceSource(side, side, dots)));
  return QRCodeReader().decode(image).text;
}

void main() {
  setUpAll(loadFonts);

  test('the code holds exactly the address of the place on this origin', () {
    const id = '0198b000-0000-7000-8000-000000000003';
    final address = labelAddress(id, origin: 'https://home.example.test');
    expect(address, 'https://home.example.test/things/$id');
    expect(read(LabelCode(address)), address);
  });

  group('the file', () {
    Future<String> make(WidgetTester tester, String name, {String path = 'Home › Garage'}) async {
      final file = await tester.runAsync(
        () => labelPdf(
          code: LabelCode('https://home.example.test/things/1'),
          name: name,
          path: path,
          type: const ArcadeType(ArcadeColors(ArcadePalette())),
          colors: const ArcadeColors(ArcadePalette()),
        ),
      );
      return latin1.decode(file!);
    }

    testWidgets('is one page, 62 mm wide and as high as the label, printed at its own size', (tester) async {
      final file = await make(tester, 'Cupboard');
      final boxes = RegExp(r'/MediaBox\s*\[\s*0 0 ([\d.]+) ([\d.]+)').allMatches(file).toList();
      expect(boxes, hasLength(1));
      const mm = 72 / 25.4;
      expect(double.parse(boxes.single[1]!) / mm, closeTo(62, 0.05));
      expect(double.parse(boxes.single[2]!) / mm, inInclusiveRange(60, 75));
      expect(file, contains('/PrintScaling/None'));
    });

    testWidgets('sets accents and the letters outside basic Latin in the fonts that it brings', (tester) async {
      final file = await make(tester, 'Étagère à Łódź', path: 'Maison › Cañón › Žižkov');
      for (final font in ['Bungee', 'AtkinsonHyperlegible']) {
        expect(file, contains(font));
      }
      expect(file, isNot(contains('/Subtype/Image')));
      expect(RegExp('/FontFile2').allMatches(file).length, greaterThanOrEqualTo(3));
    });

    testWidgets('draws a name that the fonts cannot set, or whose word is too long for the label', (tester) async {
      expect(await make(tester, 'Гараж 🔧'), contains('/Subtype/Image'));
      expect(await make(tester, 'W' * 60), contains('/Subtype/Image'));
    });
  });

  testWidgets('the drawing of a word holds the word, three bytes for each dot', (tester) async {
    const colors = ArcadeColors();
    final drawn = await tester.runAsync(
      () => drawWords('I', const ArcadeType(colors).display(14, color: colors.textOnLabel), colors.surfaceLabel),
    );
    final (:dots, :width, :height) = drawn!;
    expect(dots, hasLength(width * height * 3));
    // The one letter stands in the middle, and the paper is empty beside it.
    final columns = <int>{};
    for (var i = 0; i < width * height; i++) {
      if (dots[i * 3] < 128) columns.add(i % width);
    }
    expect(columns, isNotEmpty);
    expect(columns.reduce((a, b) => a < b ? a : b), greaterThan(width * 0.4));
    expect(columns.reduce((a, b) => a > b ? a : b), lessThan(width * 0.6));
  });

  late _Printer printer;
  List<Override> overrides() => [
    labelPrinterProvider.overrideWith((_) => printer),
    routerProvider.overrideWith(
      (ref) => GoRouter(
        initialLocation: '/things/cupboard/label',
        routes: [
          screenRoute(
            '/things/:placeId/label',
            (context, state) => LabelScreen(placeId: state.pathParameters['placeId']!),
          ),
        ],
      ),
    ),
  ];

  void labelTest(String name, Future<void> Function(Core core) body) => testWidgets(name, (tester) async {
    printer = _Printer();
    tester.view
      ..physicalSize = phone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final core = Core(tester, overrides: overrides());
    core.server.handlers['GET /api/v1/places'] = (_) => json(200, _places);
    try {
      await body(core);
      await tester.pumpWidget(const SizedBox());
      await core.wait();
    } finally {
      core.container.dispose();
    }
  });

  /// The file is made by the engine, outside the test's own time.
  Future<void> work(Core core) async {
    for (var i = 0; i < 10; i++) {
      await core.tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await core.wait();
    }
  }

  labelTest('the printed label leaves the page when the session ends', (core) async {
    await openApp(core, '/things/cupboard/label', me: member());
    expect(printer.forgotten, 0);
    core.server.handlers['GET /api/v1/places'] = (_) => notSignedIn();
    core.socket.say('places.changed');
    await core.wait();
    expect(byId('heading.label'), findsNothing);
    expect(printer.forgotten, 1);
  });

  labelTest('shows the name, the path and the code of the place', (core) async {
    await openApp(core, '/things/cupboard/label', me: member());
    expect(byId('heading.label'), findsOneWidget);
    // On the way back and on the label.
    expect(find.text('Cupboard'), findsNWidgets(2));
    expect(find.text('Home › Garage › Cupboard'), findsOneWidget);
    expect(find.bySemanticsLabel('QR code that opens this place'), findsOneWidget);
    expect(
      read(core.tester.widget<LabelCodeView>(find.byType(LabelCodeView)).code),
      labelAddress('cupboard', origin: homeOrigin),
    );
    expect(byId('link.label.back'), findsOneWidget);
  });

  labelTest('Print pressed twice prints once, and Download saves the file', (core) async {
    await openApp(core, '/things/cupboard/label', me: member());
    await core.tester.ensureVisible(byId('button.label.print'));
    await core.tester.tap(byId('button.label.print'));
    await core.tester.tap(byId('button.label.print'));
    await work(core);
    expect(printer.printed, ['Cupboard.pdf']);
    await core.tester.tap(byId('button.label.download'));
    await work(core);
    expect(printer.saved, ['Cupboard.pdf']);
    // An iPad puts the sheet at the key.
    expect(printer.from, core.tester.getRect(byId('button.label.download')));
  });

  labelTest('a phone shares the file, and says so', (core) async {
    printer.shares = true;
    await openApp(core, '/things/cupboard/label', me: member());
    expect(core.tester.getSemantics(byId('button.label.download')).label, 'Share');
  });

  labelTest('a label that cannot be made is said, and can be tried again', (core) async {
    await openApp(core, '/things/cupboard/label', me: member());
    printer.fails = true;
    await core.tester.ensureVisible(byId('button.label.print'));
    await core.tester.tap(byId('button.label.print'));
    await work(core);
    expect(find.textContaining('The label could not be made.'), findsOneWidget);
    printer.fails = false;
    await core.tester.ensureVisible(byId('button.label.print'));
    await core.tester.tap(byId('button.label.print'));
    await work(core);
    expect(printer.printed, hasLength(1));
    expect(find.textContaining('The label could not be made.'), findsNothing);
  });

  labelTest('a place that is unknown, or deleted meanwhile, shows only that it is not here', (core) async {
    await openApp(core, '/things/cupboard/label', me: member());
    core.server.handlers['GET /api/v1/places'] = (_) => json(200, _places.take(2).toList());
    core.socket.say('places.changed');
    await core.wait();
    expect(find.text("This place isn't here any more."), findsOneWidget);
    expect(byId('image.code'), findsNothing);
    expect(byId('button.label.print'), findsNothing);
  });
}
