import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app_version.dart';
import 'server_health.dart';
import 'server_origin.dart';

part 'server_feature.g.dart';

/// What a server can lack because it is older than this app, with the first release that has it. This is the only list
/// of it: a screen that needs a newer server adds its feature here, with the release that will bring it.
enum ServerFeature {
  /// The panel "Profile": the member's own name and colour.
  changeProfile('0.0.9'),

  /// The change of the member's own email, and the one that waits for its link.
  changeEmail('0.0.9'),

  /// The panel "Password".
  changePassword('0.0.9'),

  /// The panel "Two-step sign-in".
  twoStep('0.0.10'),

  /// The panel "Delete account".
  deleteAccount('0.0.10'),

  /// "Make owner".
  makeOwner('0.0.10'),

  /// An assistant that signs the member in: the address to give it, and the list of those that are connected.
  connectAssistant('0.0.10'),

  /// The page that tells an agent how to connect.
  agentSetupPage('0.0.10');

  const ServerFeature(this.since);

  /// Such as "0.0.10", without "v".
  final String since;
}

/// The oldest server this app works with, without "v". A server before 0.0.7 sends a task without `places` and `steps`,
/// which the app requires, so it can read no task. Raise it only when the app cannot read an older server at all: what
/// one part of the app lacks is a [ServerFeature].
const oldestServer = '0.0.7';

/// The server's version, such as "0.0.6", when [version] names a release older than [oldestServer]. Null otherwise, and
/// for no answer, "dev" and "1.2.3-rc.1".
String? tooOldServerVersion(String? version) => _releaseBefore(version, oldestServer);

String? _releaseBefore(String? version, String needed) {
  final release = version == null ? null : versionOfRelease(version);
  return release != null && isOlder(release, needed) ? release : null;
}

/// Not null while the server is older than the app works with: its version. The app then shows nothing but
/// `ServerTooOldScreen` (shell/too_old.dart), and the client asks for the server's health and for nothing else
/// (core/api/api.dart).
///
/// The client puts the version of each answer about the health here (core/api/api.dart). It is not derived from
/// [ServerHealth]: the session asks this before it sends, and the health listens to the session.
@Riverpod(keepAlive: true)
class ServerTooOld extends _$ServerTooOld {
  @override
  String? build() {
    ref.watch(serverOriginProvider);
    return null;
  }

  /// The server at [origin] has said that it is of [version]. What a server said that the member has left meanwhile
  /// changes nothing.
  void answered(String origin, String version) {
    if (origin != (ref.read(serverOriginProvider) ?? '')) return;
    state = tooOldServerVersion(version);
  }
}

/// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
/// place of the content, or hide a single key, and send no request for it.
///
/// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
/// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.
@riverpod
bool serverHas(Ref ref, ServerFeature feature) {
  final version = ref.watch(serverHealthProvider.select((health) => health?.version));
  return _releaseBefore(version, feature.since) == null;
}

extension ForNewerServer on Ref {
  /// [value] for a request field that came with [feature], and null, which is not sent, for a server that is too old to
  /// know the field: it would refuse the whole request.
  T? ifServerHas<T extends Object>(ServerFeature feature, T? value) => read(serverHasProvider(feature)) ? value : null;
}
