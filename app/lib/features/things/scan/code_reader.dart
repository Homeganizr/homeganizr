import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:zxing2/qrcode.dart';

/// The brightness of one picture of the camera: one byte for each dot. In both formats, Android's three planes and the
/// two of iOS, it is the first plane.
@immutable
class CameraFrame {
  const CameraFrame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.stride,
    this.step = 1,
  });

  final Uint8List bytes;
  final int width;
  final int height;

  /// The bytes from one row to the next. A row can be longer than the picture is wide, and the last one shorter.
  final int stride;

  /// The bytes from one dot to the next.
  final int step;

  /// The dots alone, row after row. Null when the numbers do not fit the bytes.
  Int8List? get dots {
    if (width <= 0 || height <= 0 || step < 1 || stride < (width - 1) * step + 1) return null;
    if (bytes.length < stride * (height - 1) + (width - 1) * step + 1) return null;
    final dots = Int8List(width * height);
    for (var y = 0; y < height; y++) {
      final from = y * stride;
      final to = y * width;
      for (var x = 0; x < width; x++) {
        dots[to + x] = bytes[from + x * step];
      }
    }
    return dots;
  }
}

/// The text of the QR code in [frame], or null. It takes a while: see [readCodeAside].
String? readCode(CameraFrame frame) {
  final dots = frame.dots;
  if (dots == null) return null;
  final CameraFrame(:width, :height) = frame;
  try {
    final light = RGBLuminanceSource.crop(dots, width, height, 0, 0, width, height);
    return QRCodeReader().decode(BinaryBitmap(HybridBinarizer(light))).text;
  } on Object {
    // No code, or half of one. The package also stumbles over some pictures (a RangeError).
    return null;
  }
}

/// [readCode] in another isolate, so that the screen does not wait.
Future<String?> readCodeAside(CameraFrame frame) => compute(readCode, frame, debugLabel: 'read a code');
