import 'dart:io';

import 'package:image_picker/image_picker.dart';

/// The folder in which the packages for the camera and for sharing put their files: the cache of the app on Android, its
/// temporary folder on iOS. Dart's own temporary folder on Android is `code_cache`, beside the cache.
Directory get packageFolder =>
    Platform.isAndroid ? Directory('${Directory.systemTemp.parent.path}/cache') : Directory.systemTemp;

/// What `image_picker` writes. iOS: `image_picker_<id>.jpg`. Android: `<uuid>/<name>` for a chosen file, `<uuid>….jpg`
/// for the camera, also after "Cancel", and `scaled_<name>` for the smaller copy.
final pictureFiles = RegExp(
  '^(image_picker_|scaled_|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})',
  caseSensitive: false,
);

/// The labels that `printing` writes to share them: into the folder itself on iOS, into `share` on Android.
final labelFiles = RegExp(r'(^share|\.pdf)$');

/// Deletes the files and folders whose name fits [ours]. It never throws: a file that stays is deleted at the next start.
Future<void> deleteFiles(Directory folder, RegExp ours) async {
  try {
    await for (final one in folder.list(followLinks: false)) {
      if (!ours.hasMatch(one.uri.pathSegments.lastWhere((part) => part.isNotEmpty))) continue;
      try {
        await one.delete(recursive: true);
      } on FileSystemException {
        // The next one may still go.
      }
    }
  } on FileSystemException {
    // There is no such folder yet.
  }
}

/// For the start of the app. Android can end the app while the camera is open, and gives the photo to its next start.
/// Nobody waits for that photo any more: the form went with the app. Labels that were shared stay until here too.
Future<void> deleteLeftFiles() async {
  if (Platform.isAndroid) {
    try {
      // The system hands the photo out once, and forgets it.
      await ImagePicker().retrieveLostData();
    } on Object {
      // Its file goes below in any case.
    }
  }
  await deleteFiles(packageFolder, pictureFiles);
  await deleteFiles(packageFolder, labelFiles);
}
