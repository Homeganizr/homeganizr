import 'dart:io';

import 'package:camera/camera.dart' show CameraLensDirection, availableCameras;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../camera_problem.dart';
import '../left_files_other.dart';
import 'picture_device.dart';
import 'pictures.dart';

PictureDevice createPictureDevice() => PhonePictures();

/// The longest side that is asked for. The server keeps 1600 (backend/internal/picture).
const _side = 3200.0;

/// The camera and the photos of a phone, through `image_picker`. It writes a copy of each picture, which goes as soon as
/// it is read.
class PhonePictures implements PictureDevice {
  PhonePictures({ImagePicker? picker, Directory? folder, Future<bool> Function()? hasCameraAtBack})
    : _picker = picker ?? ImagePicker(),
      _folder = folder ?? packageFolder,
      _hasCameraAtBack = hasCameraAtBack ?? _askForCamera;

  final ImagePicker _picker;
  final Directory _folder;
  final Future<bool> Function() _hasCameraAtBack;

  /// The camera or the choice is open. A second press would break the first one off.
  bool _open = false;

  @override
  bool get hasCamera => true;

  @override
  Future<OfferedFile?> choose({required bool camera}) async {
    if (_open) return null;
    _open = true;
    try {
      if (camera && !await _hasCameraAtBack()) throw CameraProblem.none;
      // A size and a quality make both systems write a JPEG, also from a HEIC photo; a picture that is see-through stays
      // a PNG. Without the full metadata, iOS does not ask for the whole library.
      final file = await _picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: _side,
        maxHeight: _side,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      return file == null ? null : await _read(file);
    } on PlatformException catch (error) {
      switch (error.code) {
        case 'camera_access_denied' || 'camera_access_restricted':
          throw CameraProblem.refused;
        case 'no_available_camera':
          throw CameraProblem.none;
        // iOS has no picture in this file.
        case 'invalid_image' when error.message?.contains('decode') ?? false:
          return _offer(Uint8List(0), 0);
      }
      rethrow;
    } finally {
      await deleteFiles(_folder, pictureFiles);
      _open = false;
    }
  }

  Future<OfferedFile> _read(XFile file) async {
    try {
      final size = await file.length();
      if (size <= pictureBytes) return _offer(await file.readAsBytes(), size);
      // Too large: only what tells its type is read.
      final start = await file.openRead(0, 16).expand((part) => part).toList();
      return _offer(Uint8List.fromList(start), size);
    } finally {
      await File(file.path).delete().then((_) {}, onError: (Object _) {});
    }
  }

  /// The name says nothing: Android keeps the one that the file had.
  static OfferedFile _offer(Uint8List bytes, int size) =>
      OfferedFile(name: '', type: pictureTypeOf(bytes), size: size, read: () async => bytes);

  /// `image_picker` shows an alert in English on an iPhone or iPad without a camera. Android tells by itself.
  static Future<bool> _askForCamera() async =>
      !Platform.isIOS || (await availableCameras()).any((one) => one.lensDirection == CameraLensDirection.back);

  /// There is no page that can close.
  @override
  void askBeforeLeaving(bool ask) {}
}
