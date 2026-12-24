import 'package:flutter/foundation.dart';

/// What a scanned text means for the app.
@immutable
sealed class Scanned {
  const Scanned();
}

/// The label of a place on this household's server.
final class ScannedPlace extends Scanned {
  const ScannedPlace(this.placeId);

  /// A uuid in lower case.
  final String placeId;
}

/// The label of a place on another server.
final class ScannedElsewhere extends Scanned {
  const ScannedElsewhere();
}

final class ScannedNoLabel extends Scanned {
  const ScannedNoLabel();
}

/// Exactly what `labelAddress` prints: no user name, query, fragment, encoded sign or slash at the end.
final _label = RegExp(
  r'^(https?://[^/?#@\\%\s]+)/things/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$',
  caseSensitive: false,
);

/// Null when it is no port. `Uri` reads the number only when it is asked, and throws for one that is far too large.
int? _portOf(Uri server) {
  try {
    return server.port <= 65535 ? server.port : null;
  } on FormatException {
    return null;
  }
}

/// Reads the text of a code, which anybody can have printed. Only the id of a place comes out of it: the app never opens
/// the text as an address, sends it, shows it or logs it. [origin] is where this household's server is.
Scanned readLabel(String text, {required String? origin}) {
  final label = text.length > 512 ? null : _label.firstMatch(text);
  final server = label == null ? null : Uri.tryParse(label[1]!);
  final port = server == null ? null : _portOf(server);
  if (label == null || server == null || server.host.isEmpty || port == null) return const ScannedNoLabel();
  final home = origin == null ? null : Uri.tryParse(origin);
  final same = home != null && server.scheme == home.scheme && server.host == home.host && port == home.port;
  return same ? ScannedPlace(label[2]!.toLowerCase()) : const ScannedElsewhere();
}
