import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app_version.dart';
import 'server_health.dart';

part 'server_feature.g.dart';

/// What a server can lack because it is older than this app, with the first release that has it. This is the only list
/// of it: a screen that needs a newer server adds its feature here, with the release that will bring it.
enum ServerFeature {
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

/// Whether the server has [feature]. Where it has not, show a `ServerTooOldNote` (shell/server_too_old_note.dart) in the
/// place of the content, or hide a single key, and send no request for it.
///
/// It is false only when the server says that it is an older release. A version that is no release, such as "dev" or
/// "1.2.3-rc.1", counts as new enough, and so does a server that has not answered yet.
@riverpod
bool serverHas(Ref ref, ServerFeature feature) {
  final version = ref.watch(serverHealthProvider.select((health) => health?.version));
  final release = version == null ? null : versionOfRelease(version);
  return release == null || !isOlder(release, feature.since);
}

extension ForNewerServer on Ref {
  /// [value] for a request field that came with [feature], and null, which is not sent, for a server that is too old to
  /// know the field: it would refuse the whole request.
  T? ifServerHas<T extends Object>(ServerFeature feature, T? value) => read(serverHasProvider(feature)) ? value : null;
}
