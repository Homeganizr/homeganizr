import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/things/camera_problem.dart';
import 'package:homeganizr/features/things/label/label_address.dart';
import 'package:homeganizr/features/things/scan/code_reader.dart';
import 'package:homeganizr/features/things/scan/scan_camera.dart';

import '../../support.dart';
import '../places/entries.dart';

const _id = '0198b000-0000-7000-8000-000000000003';
const _otherServer = "This label is not from your household's server.";
const _noLabel = 'This is not a Homeganizr label.';

class _Camera implements ScanCamera {
  _Camera(this.device);
  final _Device device;
  void Function(CameraFrame Function() frame)? _onFrame;

  @override
  Future<void> open(void Function(CameraFrame Function() frame) onFrame) async {
    device.log.add('open');
    if (device.asking case final asking?) await asking.future;
    if (device.problem case final problem?) throw problem;
    _onFrame = onFrame;
  }

  @override
  Widget view() => const SizedBox.expand(key: ValueKey('view'));

  @override
  Future<void> close() async => device.log.add('close');
}

/// The cameras that were opened, and what they see.
class _Device {
  final cameras = <_Camera>[];
  final log = <String>[];
  CameraProblem? problem;

  /// The question for the permission is on the screen.
  Completer<void>? asking;

  /// The text of the code in front of the camera.
  String? code;
  int reads = 0;
  Completer<void>? reading;

  ScanCamera create() {
    final camera = _Camera(this);
    cameras.add(camera);
    return camera;
  }

  Future<String?> read(CameraFrame frame) async {
    reads += 1;
    final seen = code;
    await reading?.future;
    return seen;
  }

  void frame() => cameras.last._onFrame!(() => CameraFrame(bytes: Uint8List(1), width: 1, height: 1, stride: 1));
}

void main() {
  setUpAll(loadFonts);
  late _Device device;

  List<Override> overrides() {
    device = _Device();
    return [scanCameraProvider.overrideWith((_) => device.create), codeReaderProvider.overrideWith((_) => device.read)];
  }

  void onDevice(String name, Future<void> Function(Core core) body, {Size size = phone}) =>
      testWidgets(name, (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final core = Core(tester, overrides: overrides());
        core.server.handlers[listPlaces] = (_) => json(200, house);
        try {
          await body(core);
          await tester.pumpWidget(const SizedBox());
          await core.wait();
        } finally {
          core.container.dispose();
        }
      });

  /// The camera sees [code] for a moment.
  Future<void> show(Core core, String? code) async {
    device.code = code;
    await core.wait(const Duration(milliseconds: 300));
    device.frame();
    await core.wait();
  }

  onDevice('the key on Things opens the camera, which nothing did before', (core) async {
    final router = await openApp(core, '/things', me: member());
    expect(device.cameras, isEmpty);
    await core.tester.tap(byId('link.scan'));
    await core.wait();
    expect(addressOf(router), '/things/scan');
    expect(device.log, ['open']);
    expect(find.text('Hold the code of a label inside the frame.'), findsOneWidget);
    expect(find.bySemanticsLabel('What the camera sees'), findsOneWidget);
    expect(byId('link.nav.now'), findsNothing);

    await core.tester.tap(byId('button.scan.close'));
    await core.wait();
    expect(addressOf(router), '/things');
    expect(device.log, ['open', 'close']);
  });

  onDevice('a tablet has the key too', size: computer, (core) async {
    await openApp(core, '/things', me: member());
    expect(byId('link.scan'), findsOneWidget);
  });

  testWidgets('a browser has no such key', (tester) async {
    final core = Core(tester, overrides: [scanCameraProvider.overrideWith((_) => null)]);
    addTearDown(core.container.dispose);
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things', me: member());
    expect(byId('section.tree'), findsOneWidget);
    expect(byId('link.scan'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await core.wait();
  });

  onDevice('"Back" of Android closes the scanner', (core) async {
    final router = await openApp(core, '/things/scan', me: member());
    await core.tester.binding.handlePopRoute();
    await core.wait();
    expect(addressOf(router), '/things');
    expect(device.log, ['open', 'close']);
  });

  onDevice('the label of a place opens it once, and closes the camera', (core) async {
    final router = await openApp(core, '/things/scan', me: member());
    await show(core, null);
    expect(addressOf(router), '/things/scan');
    device.code = labelAddress(_id.toUpperCase(), origin: homeOrigin);
    await core.wait(const Duration(milliseconds: 300));
    device
      ..frame()
      ..frame();
    await core.wait();
    expect(addressOf(router), '/things/$_id');
    expect(device.log, ['open', 'close']);
    // A place that is not there any more.
    await core.wait();
    expect(find.text("This place isn't here any more."), findsOneWidget);
  });

  onDevice('another code gets one plain line, nothing of its text, and the scan goes on', (core) async {
    final router = await openApp(core, '/things/scan', me: member());
    await show(core, 'https://secret.example.test/pay?me=1');
    expect(find.text(_noLabel), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    final note = core.tester.element(find.text(_noLabel));
    await show(core, 'something else');
    expect(core.tester.element(find.text(_noLabel)), same(note));
    await show(core, 'https://other.example.test/things/$_id');
    expect(find.text(_otherServer), findsOneWidget);
    expect(find.text(_noLabel), findsNothing);
    expect(addressOf(router), '/things/scan');
    expect(core.server.sent.where((one) => one.uri.host != 'home.example.test'), isEmpty);
    await show(core, labelAddress(_id, origin: homeOrigin));
    expect(addressOf(router), '/things/$_id');
  });

  onDevice('about four pictures a second are read, one at a time', (core) async {
    await openApp(core, '/things/scan', me: member());
    await core.wait(const Duration(seconds: 1));
    for (var i = 0; i < 30; i++) {
      device.frame();
      await core.tester.pump(const Duration(milliseconds: 33));
    }
    expect(device.reads, inInclusiveRange(3, 5));

    await core.wait(const Duration(seconds: 1));
    final before = device.reads;
    final reading = device.reading = Completer<void>();
    for (var i = 0; i < 30; i++) {
      device.frame();
      await core.tester.pump(const Duration(milliseconds: 33));
    }
    expect(device.reads, before + 1);
    reading.complete();
    await core.wait();
  });

  void life(Core core, List<AppLifecycleState> states) =>
      states.forEach(core.tester.binding.handleAppLifecycleStateChanged);
  const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  onDevice('the camera stops while the app is in the background', (core) async {
    final router = await openApp(core, '/things/scan', me: member());
    // A code that is read too late opens nothing.
    device
      ..code = labelAddress(_id, origin: homeOrigin)
      ..reading = Completer<void>();
    await core.wait(const Duration(milliseconds: 300));
    device.frame();
    life(core, away);
    await core.wait();
    expect(device.log, ['open', 'close']);
    device.reading!.complete();
    device.reading = null;
    life(core, back);
    await core.wait();
    expect(device.log, ['open', 'close', 'open']);
    expect(addressOf(router), '/things/scan');
    await show(core, device.code);
    expect(addressOf(router), '/things/$_id');
  });

  onDevice('the question for the permission does not stop the camera', (core) async {
    device.asking = Completer<void>();
    await openApp(core, '/things/scan', me: member());
    life(core, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    device.asking!.complete();
    await core.wait();
    expect(device.log, ['open']);
    expect(find.bySemanticsLabel('What the camera sees'), findsOneWidget);
  });

  onDevice('a screen that closes before the camera is open lets go of it', (core) async {
    device.asking = Completer<void>();
    final router = await openApp(core, '/things/scan', me: member());
    router.go('/things');
    await core.wait();
    device.asking!.complete();
    await core.wait();
    expect(device.log, ['open', 'close']);
  });

  for (final (problem, words) in [
    (CameraProblem.refused, 'The camera is not allowed. Allow it for Homeganizr in the settings of this device.'),
    (CameraProblem.none, 'No camera was found on this device.'),
    (CameraProblem.failed, 'The camera did not start. Close this screen and try again.'),
  ]) {
    onDevice('a camera that is ${problem.name} is said, and tried again on return', (core) async {
      device.problem = problem;
      await openApp(core, '/things/scan', me: member());
      expect(find.text(words), findsOneWidget);
      expect(find.bySemanticsLabel('What the camera sees'), findsNothing);
      expect(byId('button.scan.close'), findsOneWidget);
      device.problem = null;
      life(core, [...away, ...back]);
      await core.wait();
      expect(find.text(words), findsNothing);
      expect(find.bySemanticsLabel('What the camera sees'), findsOneWidget);
    });
  }

  for (final language in ['en', 'fr', 'es']) {
    for (final size in [const Size(320, 568), const Size(568, 320), const Size(820, 1180), const Size(1180, 820)]) {
      onDevice('large words fit at ${size.width} by ${size.height} in $language', size: size, (core) async {
        core.tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openApp(core, '/things/scan', me: member(language: language));
        await show(core, 'x');
        expect(core.tester.takeException(), isNull);
        final window = Offset.zero & size;
        final close = core.tester.getRect(byId('button.scan.close'));
        expect(window.contains(close.topLeft) && window.contains(close.bottomRight), isTrue);
        final view = core.tester.getSize(byId('image.scan'));
        expect(view.shortestSide, greaterThan(120));
      });
    }
  }
}
