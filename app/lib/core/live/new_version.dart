import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../build_flags.dart';
import '../device/window.dart';

part 'new_version.g.dart';

/// A release is a tag `vX.Y.Z` (or `X.Y.Z`). Anything else, like "dev", "v0.1.0-3-gabc123" or "abc123-dirty", is not.
final _release = RegExp(r'^v?(\d+\.\d+\.\d+)$');

/// "1.2.0" for the release "v1.2.0" or "1.2.0", and null for any other version.
String? releaseNumber(String version) => _release.firstMatch(version)?[1];

/// Whether the server runs another release than this build. False unless both are releases.
bool isNewVersion(String server, String own) {
  final (theirs, ours) = (releaseNumber(server), releaseNumber(own));
  return theirs != null && ours != null && theirs != ours;
}

/// The version of this build. A test replaces it.
@Riverpod(keepAlive: true)
String ownVersion(Ref ref) => buildVersion;

/// Whether the server has said in a `hello` that it runs another release. Once it has, this stays true until the page is
/// loaded again: a later `hello`, a closed connection and a sign-out do not take it back.
@Riverpod(keepAlive: true)
class NewVersion extends _$NewVersion {
  @override
  bool build() => false;

  /// Only the live connection calls this. Without a page to load again there is nothing to say: a phone gets its new
  /// version from its shop.
  void heard(String serverVersion) {
    if (!ref.read(browserPageProvider).canReload) return;
    if (isNewVersion(serverVersion, ref.read(ownVersionProvider))) state = true;
  }
}
