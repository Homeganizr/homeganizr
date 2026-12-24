import 'picture_device.dart';
import 'pictures.dart';

PictureDevice createPictureDevice() => const _OtherDevice();

/// The phone apps bring their camera and their files, and change a HEIC photo into a JPEG. Until then nothing opens.
class _OtherDevice implements PictureDevice {
  const _OtherDevice();

  @override
  bool get hasCamera => true;

  @override
  Future<OfferedFile?> choose({required bool camera}) async => null;

  @override
  void askBeforeLeaving(bool ask) {}
}
