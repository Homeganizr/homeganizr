import 'dart:convert';

import 'gen/homeganizr_api.dart';

/// The message in a frame of the live connection, or null when the frame breaks the contract.
///
/// A type that this build does not know gives a [WSMessageUnknown]: the server is newer than this window. The caller
/// ignores both, so that neither reaches a screen.
WSMessage? readLiveMessage(Object? frame) {
  if (frame is! String) return null;
  try {
    return WSMessage.fromJson(jsonDecode(frame) as Map<String, Object?>);
    // The generated code reports a wrong shape with an Error as well as with an Exception.
  } on Object {
    return null;
  }
}
