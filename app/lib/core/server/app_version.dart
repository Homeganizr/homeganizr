import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../live/new_version.dart';
import 'server_origin.dart';

part 'app_version.g.dart';

/// The header that tells the server which version of the app asks.
const appVersionHeader = 'Homeganizr-App-Version';

final _numbers = RegExp(r'^([0-9]{1,9})\.([0-9]{1,9})\.([0-9]{1,9})$');

/// Whether [text] is a version as the server reads it: three numbers with dots, without "v", build number or suffix.
bool isVersion(String text) => _numbers.hasMatch(text);

/// Whether [version] is older than [other], number by number: 0.0.9 is older than 0.0.10. False when one of them is no
/// version.
bool isOlder(String version, String other) {
  final (ours, theirs) = (_numbers.firstMatch(version), _numbers.firstMatch(other));
  if (ours == null || theirs == null) return false;
  for (var part = 1; part <= 3; part++) {
    final difference = int.parse(ours[part]!) - int.parse(theirs[part]!);
    if (difference != 0) return difference < 0;
  }
  return false;
}

/// The version that the app tells the server, such as "1.2.3". Null when it is not known: the app then says nothing,
/// and no server refuses it.
///
/// On a phone, `readDevice` puts the version of the installed app here. In a browser it is the release that this build
/// was made from. Never ask `package_info_plus` there: it reads a file of the server, so an old page would give the
/// version of the new server.
@Riverpod(keepAlive: true)
String? appVersion(Ref ref) => kIsWeb ? versionOfRelease(ref.watch(ownVersionProvider)) : null;

/// "1.2.3" for the release "v1.2.3" or "1.2.3", and null for any other build.
String? versionOfRelease(String release) {
  final version = releaseNumber(release);
  return version != null && isVersion(version) ? version : null;
}

/// This app is older than its server works with.
typedef AppTooOld = ({String own, String needed});

/// Whether this app is too old for its server. While this is not null, the app shows nothing but `TooOldScreen`
/// (shell/too_old.dart), and the client sends nothing (core/api/api.dart).
///
/// It is held in memory only. It ends when the server changes, or when the app starts again.
@Riverpod(keepAlive: true)
class TooOld extends _$TooOld {
  @override
  AppTooOld? build() {
    ref.watch(serverOriginProvider);
    return null;
  }

  /// The server at [origin] works with [needed] and newer versions, and this app is older. What a server said that the
  /// member has left meanwhile changes nothing.
  void found(String origin, String needed) {
    final own = ref.read(appVersionProvider);
    if (own == null || origin != (ref.read(serverOriginProvider) ?? '')) return;
    state = (own: own, needed: needed);
  }
}
