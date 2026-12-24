import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../core/api/api.dart';
import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';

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

/// A stored picture. The browser sends the session cookie with the request, and asks the server each time whether its
/// own copy may still be shown. A changed picture has another id, so no old copy shows.
///
/// The phone apps need the session in the request; the work on them brings it.
ImageProvider storedPicture(Picture picture, {required bool large}) =>
    NetworkImage('$apiOrigin/api/v1/pictures/${picture.id}?size=${large ? 'large' : 'small'}');

/// A picture that is chosen and not sent. A photo of a phone is far larger than the room it is shown in.
ImageProvider chosenPicture(PickedPicture picture) => ResizeImage(MemoryImage(picture.bytes), width: 1000);

/// The refusals whose words, the server's, say what is wrong with the file or why it cannot be taken now.
const _spoken = {
  'unsupported_media_type',
  'unsupported_picture',
  'unreadable_picture',
  'picture_too_many_pixels',
  'payload_too_large',
  'too_many_pictures',
  'too_many_requests',
  'upload_interrupted',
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
