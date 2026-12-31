import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import 'stored_image_other.dart' if (dart.library.js_interop) 'stored_image_web.dart' as device;

/// What the server takes (the contract's limit).
const pictureBytes = 10000000;
const pictureTypes = ['image/jpeg', 'image/png', 'image/webp'];

/// A picture file that the member chose and that the app has read. It is not stored anywhere yet.
@immutable
class PickedPicture {
  const PickedPicture(this.bytes);
  final Uint8List bytes;
}

/// A file as the device offers it, before it is read.
class OfferedFile {
  const OfferedFile({required this.name, required this.type, required this.size, required this.read});

  final String name;

  /// Empty when the device does not know it.
  final String type;
  final int size;
  final Future<Uint8List> Function() read;
}

enum PictureProblem { type, size }

/// Why a file is not worth sending, or null. A file without a type is judged by its name: the server decides from the
/// content in any case.
PictureProblem? pictureProblem(OfferedFile file) {
  final known = file.type.isEmpty
      ? RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(file.name)
      : pictureTypes.contains(file.type);
  if (!known) return PictureProblem.type;
  return file.size > pictureBytes ? PictureProblem.size : null;
}

/// The type of a picture by its first bytes, for a device whose files have no type that can be believed. Another content
/// has a type that [pictureProblem] refuses.
String pictureTypeOf(List<int> bytes) {
  bool has(int at, List<int> sign) =>
      bytes.length >= at + sign.length &&
      [for (var i = 0; i < sign.length; i++) bytes[at + i] == sign[i]].every((ok) => ok);
  if (has(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (has(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'image/png';
  // "RIFF", the size, "WEBP".
  if (has(0, const [0x52, 0x49, 0x46, 0x46]) && has(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  return 'application/octet-stream';
}

/// A stored picture, as the member who is signed in may see it. A changed picture has another id, so no old copy shows.
ImageProvider storedPicture(WidgetRef ref, Picture picture, {required bool large}) =>
    device.storedImage(ref, '/api/v1/pictures/${picture.id}', size: large ? 'large' : 'small');

/// A picture that is chosen and not sent. A photo of a phone is far larger than the room it is shown in.
ImageProvider chosenPicture(PickedPicture picture) => ResizeImage(MemoryImage(picture.bytes), width: 1000);

/// The refusals whose words, the server's, say what is wrong with the file or why it cannot be taken now or here.
const _spoken = {
  'unsupported_media_type',
  'unsupported_picture',
  'unreadable_picture',
  'picture_too_many_pixels',
  'payload_too_large',
  'too_many_pictures',
  'too_many_requests',
  'upload_interrupted',
  'not_in_public_demo',
};

/// What to say when a picture was not saved.
String sendNote(AppLocalizations texts, Refused<Object?> refused) =>
    _spokenWords(refused) ?? (_tooLargeOnTheWay(refused) ? texts.pictureNotAccepted : texts.pictureFailed);

/// The line under "The picture of … was not saved". The general line says that again, so there only what to do is said.
String unsentReason(AppLocalizations texts, Refused<Object?> refused) =>
    _spokenWords(refused) ?? (_tooLargeOnTheWay(refused) ? texts.pictureNotAccepted : texts.pictureRetry);

String? _spokenWords(Refused<Object?> refused) => _spoken.contains(refused.code) ? refused.words : null;

/// A 413 without the app's own code comes from something in front of the server, such as a proxy with a lower limit.
/// Trying again can never work.
bool _tooLargeOnTheWay(Refused<Object?> refused) => refused.status == 413 && !_spoken.contains(refused.code);
