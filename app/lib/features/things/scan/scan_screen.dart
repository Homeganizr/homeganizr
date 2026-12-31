import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../../../core/device/device.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/server/server_origin.dart';
import '../../../design/design.dart';
import '../../../shell/demo_note.dart';
import '../../../shell/shell.dart';
import '../camera_problem.dart';
import 'code_reader.dart';
import 'scan_camera.dart';
import 'scanned.dart';

const scanPath = '/things/scan';

/// The key on Things that opens the scanner. Nothing in a browser: see [canScan].
class ScanKey extends ConsumerWidget {
  const ScanKey({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(scanCameraProvider) == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeSpace.s5),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ArcadeButton.link(
          id: 'scan',
          label: context.l10n.scanKey,
          url: scanPath,
          onPressed: () => context.go(scanPath),
        ),
      ),
    );
  }
}

/// Reads the label of a place with the camera and opens the place. The camera runs only while this screen is open and on
/// the front.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  /// About four pictures a second.
  static const pause = Duration(milliseconds: 250);

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  late final AppLifecycleListener _life;

  /// The camera that is open.
  ScanCamera? _camera;

  /// Goes up each time the camera is to open or to close. What belongs to an earlier number is dropped.
  int _turn = 0;

  /// Openings and closings, one after the other: the system has one camera.
  Future<void> _work = Future.value();

  CameraProblem? _problem;

  /// What the last code was, when it opened nothing.
  Scanned? _refused;

  bool _reading = false;
  Duration? _readAt;

  @override
  void initState() {
    super.initState();
    // Not "inactive": the question for the permission does that too.
    _life = AppLifecycleListener(onHide: _stop, onShow: _start);
    _start();
  }

  @override
  void dispose() {
    _life.dispose();
    _letGo();
    super.dispose();
  }

  void _start() {
    if (_camera != null) return;
    final turn = _turn += 1;
    final create = ref.read(scanCameraProvider);
    if (create == null) return;
    _work = _work.then((_) => _open(create, turn));
  }

  Future<void> _open(ScanCamera Function() create, int turn) async {
    if (turn != _turn) return;
    final camera = create();
    CameraProblem? problem;
    try {
      await camera.open((frame) => _look(turn, frame));
    } on Object catch (error) {
      problem = error is CameraProblem ? error : CameraProblem.failed;
    }
    if (turn != _turn || problem != null) await camera.close();
    if (turn != _turn || !mounted) return;
    setState(() {
      _problem = problem;
      _camera = problem == null ? camera : null;
    });
  }

  void _stop() {
    if (mounted) setState(_letGo);
  }

  void _letGo() {
    _turn += 1;
    final camera = _camera;
    _camera = null;
    if (camera != null) _work = _work.then((_) => camera.close());
  }

  /// A picture of the camera. Most of them are dropped: one at a time is read, and only a few in a second.
  void _look(int turn, CameraFrame Function() frame) {
    if (turn != _turn || _reading) return;
    final now = ref.read(deviceTimeProvider).elapsed();
    if (_readAt case final before? when now - before < ScanScreen.pause) return;
    _readAt = now;
    _reading = true;
    unawaited(
      ref
          .read(codeReaderProvider)(frame())
          .then((text) {
            if (text != null && turn == _turn && mounted) _take(text);
          })
          .catchError((Object _) {})
          .whenComplete(() => _reading = false),
    );
  }

  /// [text] is whatever somebody printed: only the answer of [readLabel] leaves this method.
  void _take(String text) {
    switch (readLabel(text, origin: ref.read(serverOriginProvider))) {
      case ScannedPlace(:final placeId):
        _stop();
        context.go('/things/$placeId');
      case final refused:
        // The same code is still in the frame, in most cases.
        if (_refused.runtimeType != refused.runtimeType) setState(() => _refused = refused);
    }
  }

  void _close() => context.go('/things');

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final note = switch ((_problem, _refused)) {
      (CameraProblem.refused, _) => texts.cameraRefused,
      (CameraProblem.none, _) => texts.cameraNone,
      (CameraProblem.failed, _) => texts.scanFailed,
      (null, ScannedElsewhere()) => texts.scanOtherServer,
      (null, ScannedNoLabel()) => texts.scanNotALabel,
      _ => null,
    };
    final view = _View(camera: _camera, label: texts.scanView);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const DemoBanner(),
        ScreenHeading(
          title: texts.scanKey,
          child: Heading(texts.scanKey, look: HeadingLook.h2, level: 1, id: 'page'),
        ),
        NoteRegion(id: 'scan', gap: ArcadeSpace.s3, child: note == null ? null : Note(note)),
        if (_problem == null)
          Padding(
            padding: const EdgeInsets.only(top: ArcadeSpace.s3),
            child: ArcadeText(texts.scanHelp, style: context.type.body),
          ),
      ],
    );
    final close = Padding(
      padding: const EdgeInsets.only(top: ArcadeSpace.s4, right: ArcadeDepth.md, bottom: ArcadeDepth.md),
      child: ArcadeButton(id: 'scan.close', label: texts.scanClose, variant: ButtonVariant.primary, onPressed: _close),
    );
    return PopScope(
      canPop: false,
      // The key "Back" of Android.
      onPopInvokedWithResult: (popped, _) => popped ? null : _close(),
      child: Scaffold(
        backgroundColor: context.colors.surfacePage,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, room) {
              final wide = room.maxWidth > room.maxHeight;
              // The words scroll when they are large. The key stays in sight.
              final side = Padding(
                padding: const EdgeInsets.all(ArcadeSpace.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: SingleChildScrollView(child: words)),
                    close,
                  ],
                ),
              );
              return Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: view),
                  ConstrainedBox(
                    constraints: wide
                        ? BoxConstraints.tightFor(width: (room.maxWidth * 0.45).clamp(0, 420))
                        : BoxConstraints(maxHeight: room.maxHeight * 0.6),
                    child: side,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// What the camera sees, with the frame to aim with.
class _View extends StatelessWidget {
  const _View({required this.camera, required this.label});

  final ScanCamera? camera;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      color: colors.surfaceWell,
      child: camera == null
          ? null
          : Semantics(
              container: true,
              identifier: 'image.scan',
              image: true,
              label: label,
              child: ExcludeSemantics(
                child: CustomPaint(
                  foregroundPainter: _FramePainter(colors.stateLit),
                  child: SizedBox.expand(child: camera!.view()),
                ),
              ),
            ),
    );
  }
}

/// The four corners of a square in the middle.
class _FramePainter extends CustomPainter {
  const _FramePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide * 0.7;
    final box = Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side);
    final arm = side / 5;
    final corners = Path();
    for (final (corner, across, down) in [
      (box.topLeft, arm, arm),
      (box.topRight, -arm, arm),
      (box.bottomLeft, arm, -arm),
      (box.bottomRight, -arm, -arm),
    ]) {
      corners
        ..moveTo(corner.dx + across, corner.dy)
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(corner.dx, corner.dy + down);
    }
    canvas.drawPath(
      corners,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.color != color;
}
