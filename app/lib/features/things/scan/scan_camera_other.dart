import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

import '../camera_problem.dart';
import 'code_reader.dart';
import 'scan_camera.dart';

const canScan = true;
const ScanCamera Function() openScanCamera = _PhoneCamera.new;

class _PhoneCamera implements ScanCamera {
  CameraController? _controller;

  @override
  Future<void> open(void Function(CameraFrame Function() frame) onFrame) async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraProblem.none;
      final controller = _controller = CameraController(
        cameras.where((one) => one.lensDirection == CameraLensDirection.back).firstOrNull ?? cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
        // Both systems have it, and its first plane is the brightness.
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      await controller.startImageStream((image) => onFrame(() => frameOf(image)));
    } on CameraProblem {
      rethrow;
    } on CameraException catch (error) {
      await close();
      throw error.code.startsWith('CameraAccess') ? CameraProblem.refused : CameraProblem.failed;
    } on Object {
      await close();
      throw CameraProblem.failed;
    }
  }

  @override
  Widget view() => ClipRect(
    child: FittedBox(
      fit: BoxFit.cover,
      // The preview takes the largest size of its own shape in this room.
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 1000),
        child: CameraPreview(_controller!),
      ),
    ),
  );

  @override
  Future<void> close() async {
    final controller = _controller;
    _controller = null;
    try {
      if (controller?.value.isStreamingImages ?? false) await controller!.stopImageStream();
    } on Object {
      // It is closed below in any case.
    }
    try {
      await controller?.dispose();
    } on Object {
      // It is gone already.
    }
  }
}

/// The brightness of a picture in the format `yuv420`.
@visibleForTesting
CameraFrame frameOf(CameraImage image) {
  final light = image.planes.first;
  return CameraFrame(
    bytes: light.bytes,
    width: image.width,
    height: image.height,
    stride: light.bytesPerRow,
    // iOS says nothing: there is nothing between its dots.
    step: light.bytesPerPixel ?? 1,
  );
}
