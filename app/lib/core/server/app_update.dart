import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/device.dart';
import '../device/window.dart';
import 'app_version.dart';
import 'server_health.dart';

part 'app_update.g.dart';

/// Where the device keeps the version whose note the member put away.
const dismissedUpdateKey = 'homeganizr.update.dismissed';

/// The version of the app that the server recommends, while this app is older and the member has not put its note away.
/// Null otherwise, and always in a browser: the server brings the web app with it.
///
/// It blocks nothing. An app that is too old to work with the server at all is a [TooOld].
@Riverpod(keepAlive: true)
class AppUpdate extends _$AppUpdate {
  @override
  String? build() {
    final recommended = ref.watch(serverHealthProvider.select((health) => health?.recommendedAppVersion));
    final own = ref.watch(appVersionProvider);
    if (recommended == null || own == null || ref.watch(browserPageProvider).canReload) return null;
    if (!isOlder(own, recommended)) return null;
    final dismissed = ref.watch(deviceStorageProvider).read(dismissedUpdateKey);
    // A stored text that is no version hides nothing.
    final isNews = dismissed == null || !isVersion(dismissed) || isOlder(dismissed, recommended);
    return isNews ? recommended : null;
  }

  /// "Not now": the note stays away on this device until the server recommends a higher version.
  void dismiss() {
    final recommended = state;
    if (recommended == null) return;
    ref.read(deviceStorageProvider).write(dismissedUpdateKey, recommended);
    state = null;
  }
}
