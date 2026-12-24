import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'picture_device_other.dart' if (dart.library.js_interop) 'picture_device_web.dart' as device;
import 'pictures.dart';

part 'picture_device.g.dart';

/// What pictures need from the device.
abstract interface class PictureDevice {
  /// A phone or a tablet: it has a camera worth a key of its own.
  bool get hasCamera;

  /// Opens the camera, or the choice of a file. Null when the member chose nothing. Call it straight from the press:
  /// a browser opens nothing by itself. It throws a `CameraProblem` when the camera does not open.
  Future<OfferedFile?> choose({required bool camera});

  /// Whether the browser asks before the page goes away. A picture cannot be sent so that it outlives its page.
  void askBeforeLeaving(bool ask);
}

@Riverpod(keepAlive: true)
PictureDevice pictureDevice(Ref ref) => device.createPictureDevice();
