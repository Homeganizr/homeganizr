import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../camera_problem.dart';
import 'code_reader.dart';
import 'scan_camera_other.dart' if (dart.library.js_interop) 'scan_camera_web.dart' as device;

part 'scan_camera.g.dart';

/// The camera, from one opening to its closing.
abstract interface class ScanCamera {
  /// Opens the camera at the back, without sound, and asks for the permission when it is not there yet. It throws a
  /// [CameraProblem]. [onFrame] gets the pictures until [close].
  Future<void> open(void Function(CameraFrame Function() frame) onFrame);

  /// What the camera sees, which fills its room. Only between [open] and [close].
  Widget view();

  /// It never throws.
  Future<void> close();
}

/// Whether this app has a camera to scan with: on phones and tablets. A browser has none, and its phone opens a label
/// with its own camera.
const bool canScan = device.canScan;

/// Makes the camera. Null where the app cannot scan.
@Riverpod(keepAlive: true)
ScanCamera Function()? scanCamera(Ref ref) => device.openScanCamera;

@Riverpod(keepAlive: true)
Future<String?> Function(CameraFrame frame) codeReader(Ref ref) => readCodeAside;
