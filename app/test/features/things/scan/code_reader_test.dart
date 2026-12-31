import 'dart:typed_data';

import 'package:camera/camera.dart';
// `camera` has no other way to make a picture.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart'
    show CameraImageData, CameraImageFormat, CameraImagePlane;
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/label/label_address.dart';
import 'package:homeganizr/features/things/scan/code_reader.dart';
import 'package:homeganizr/features/things/scan/scan_camera_other.dart';

const _width = 640;
const _height = 480;
final _address = labelAddress('0198b000-0000-7000-8000-000000000003', origin: 'https://home.example.test');

/// The brightness of a picture with [code] in it, on a grey wall. The bytes between the rows hold noise.
Uint8List _light(QrSquares? code, {required int stride, bool shortLastRow = false}) {
  final bytes = Uint8List(stride * _height);
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < stride; x++) {
      bytes[y * stride + x] = x < _width ? 120 : (x * y) % 256;
    }
  }
  if (code != null) {
    const scale = 6;
    const left = 90;
    const top = 40;
    void square(int x, int y, int side, int light) {
      for (var row = 0; row < side; row++) {
        final from = (top + y + row) * stride + left + x;
        bytes.fillRange(from, from + side, light);
      }
    }

    square(0, 0, code.size * scale, 230);
    for (final at in code.dark) {
      square(at.dx.toInt() * scale, at.dy.toInt() * scale, scale, 25);
    }
  }
  return shortLastRow ? Uint8List.sublistView(bytes, 0, stride * (_height - 1) + _width) : bytes;
}

CameraImagePlane _plane(Uint8List bytes, int stride, {int? step}) =>
    CameraImagePlane(bytes: bytes, bytesPerRow: stride, bytesPerPixel: step);

/// Three planes. The last row has no filling.
CameraImage _android(QrSquares? code) => CameraImage.fromPlatformInterface(
  CameraImageData(
    format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
    width: _width,
    height: _height,
    planes: [
      _plane(_light(code, stride: 704, shortLastRow: true), 704, step: 1),
      _plane(Uint8List(704 * _height ~/ 2), 704, step: 2),
      _plane(Uint8List(704 * _height ~/ 2), 704, step: 2),
    ],
  ),
);

/// Two planes.
CameraImage _ios(QrSquares? code) => CameraImage.fromPlatformInterface(
  CameraImageData(
    format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 875704438),
    width: _width,
    height: _height,
    planes: [_plane(_light(code, stride: 672), 672), _plane(Uint8List(672 * _height ~/ 2), 672)],
  ),
);

void main() {
  for (final (system, picture) in [('Android', _android), ('iOS', _ios)]) {
    test('the code of a label is read from a picture of $system', () async {
      final frame = frameOf(picture(QrSquares(_address)));
      expect(readCode(frame), _address);
      expect(await readCodeAside(frame), _address);
    });

    test('a picture of $system without a code gives nothing', () {
      expect(readCode(frameOf(picture(null))), isNull);
    });
  }

  test('dots that stand apart are read', () {
    final frame = CameraFrame(
      bytes: Uint8List.fromList([1, 9, 2, 9, 9, 3, 9, 4]),
      width: 2,
      height: 2,
      stride: 5,
      step: 2,
    );
    expect(frame.dots, [1, 2, 3, 4]);
  });

  test('a picture whose numbers do not fit gives nothing', () {
    for (final (width, height, stride) in [(0, 4, 4), (4, 0, 4), (4, 4, 3), (4, 5, 4), (-1, -1, 4)]) {
      expect(readCode(CameraFrame(bytes: Uint8List(16), width: width, height: height, stride: stride)), isNull);
    }
  });
}
