import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/things/camera_problem.dart';
import 'package:homeganizr/features/things/left_files_other.dart';
import 'package:homeganizr/features/things/pictures/picture_device_other.dart';
import 'package:homeganizr/features/things/pictures/pictures.dart';
import 'package:image_picker/image_picker.dart';

import 'support.dart';

/// Writes a file as the package does, and answers its path.
class _Picker extends Fake implements ImagePicker {
  FutureOr<XFile?> Function() answer = () => null;
  final asked = <(ImageSource, bool)>[];

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    asked.add((source, requestFullMetadata));
    // Without one of them, a HEIC photo stays what it is.
    expect(maxWidth != null && maxHeight != null && imageQuality! < 100, isTrue);
    return answer();
  }
}

const _uuid = '0198b000-0000-7000-8000-000000000003';
final _heic = [0, 0, 0, 24, ...'ftypheic'.codeUnits, 0, 0, 0, 0];

void main() {
  late Directory folder;
  late _Picker picker;
  late PhonePictures device;
  var camera = true;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('pictures');
    addTearDown(() => folder.deleteSync(recursive: true));
    picker = _Picker();
    camera = true;
    device = PhonePictures(picker: picker, folder: folder, hasCameraAtBack: () async => camera);
  });

  XFile written(String name, List<int> bytes) {
    final file = File('${folder.path}/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    return XFile(file.path);
  }

  List<String> left() => [for (final one in folder.listSync()) one.uri.pathSegments.lastWhere((part) => part != '')];

  test('the camera and the photos open, without the question for the whole library', () async {
    expect(await device.choose(camera: true), isNull);
    expect(await device.choose(camera: false), isNull);
    expect(picker.asked, [(ImageSource.camera, false), (ImageSource.gallery, false)]);
  });

  test('a photo is read, and no copy of it stays', () async {
    picker.answer = () {
      // Android: the copy of the original, the smaller one, and an empty file for the camera.
      written('$_uuid/IMG_1.heic', _heic);
      written('${_uuid}123.jpg', const []);
      written('other.txt', const []);
      return written('scaled_IMG_1.heic', png);
    };
    final file = (await device.choose(camera: false))!;
    expect(left(), ['other.txt']);
    expect(file.type, 'image/png');
    expect(pictureProblem(file), isNull);
    expect(await file.read(), png);
  });

  test('the content decides, not the name', () async {
    picker.answer = () => written('image_picker_1.jpg', _heic);
    expect(pictureProblem((await device.choose(camera: false))!), PictureProblem.type);
    expect(left(), isEmpty);

    picker.answer = () => written('image_picker_2.jpg', [...png, ...Uint8List(pictureBytes)]);
    final large = (await device.choose(camera: false))!;
    expect(pictureProblem(large), PictureProblem.size);
    expect(left(), isEmpty);
  });

  test('a file that cannot be read fails, and nothing of it stays', () async {
    picker.answer = () {
      written('$_uuid/a.jpg', png);
      return XFile('${folder.path}/scaled_gone.jpg');
    };
    await expectLater(device.choose(camera: false), throwsA(isA<FileSystemException>()));
    expect(left(), isEmpty);
  });

  test('a camera that is refused or missing is told apart', () async {
    for (final (code, problem) in [
      ('camera_access_denied', CameraProblem.refused),
      ('camera_access_restricted', CameraProblem.refused),
      ('no_available_camera', CameraProblem.none),
    ]) {
      picker.answer = () => throw PlatformException(code: code);
      await expectLater(device.choose(camera: true), throwsA(problem));
    }
    picker.asked.clear();
    camera = false;
    await expectLater(device.choose(camera: true), throwsA(CameraProblem.none));
    expect(picker.asked, isEmpty);
  });

  test('a file in which iOS finds no picture is one of the wrong type', () async {
    picker.answer = () => throw PlatformException(code: 'invalid_image', message: 'Could not decode image data.');
    expect(pictureProblem((await device.choose(camera: false))!), PictureProblem.type);
  });

  test('a second press while the camera is open opens nothing', () async {
    final photo = Completer<XFile?>();
    picker.answer = () => photo.future;
    final first = device.choose(camera: true);
    expect(await device.choose(camera: true), isNull);
    expect(picker.asked, hasLength(1));
    photo.complete(null);
    await first;
    await device.choose(camera: true);
    expect(picker.asked, hasLength(2));
  });

  test('the first bytes tell the type', () {
    for (final (bytes, type) in [
      ([0xFF, 0xD8, 0xFF, 0xE1], 'image/jpeg'),
      (png, 'image/png'),
      ([...'RIFF'.codeUnits, 1, 2, 3, 4, ...'WEBP'.codeUnits], 'image/webp'),
    ]) {
      expect(pictureTypeOf(bytes), type);
    }
    for (final bytes in [
      <int>[],
      [0xFF, 0xD8],
      'GIF89a'.codeUnits,
      _heic,
      [...'RIFF'.codeUnits, 1, 2, 3, 4, ...'WAVE'.codeUnits],
      '<svg xmlns='.codeUnits,
    ]) {
      expect(pictureTypes, isNot(contains(pictureTypeOf(bytes))));
    }
  });

  test('what earlier runs left goes, and nothing else', () async {
    written('share/Garage.pdf', png);
    written('Garage.pdf', png);
    written('shared_prefs.txt', png);
    await deleteFiles(folder, labelFiles);
    expect(left(), ['shared_prefs.txt']);
    await deleteFiles(Directory('${folder.path}/none'), labelFiles);
  });
}
