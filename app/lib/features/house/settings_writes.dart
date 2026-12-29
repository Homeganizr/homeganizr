import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/device/device.dart';
import '../../core/live/live_event.dart';
import '../../core/query/query_hub.dart';
import '../../core/query/write.dart';
import '../../core/session/pending_language.dart';
import '../../core/session/session.dart';

part 'settings_writes.g.dart';

/// Saves the household's time zone.
@Riverpod(keepAlive: true)
SettingsWrites settingsWrites(Ref ref) => SettingsWrites(ref);

class SettingsWrites {
  SettingsWrites(this._ref);
  final Ref _ref;

  Session get _session => _ref.read(sessionProvider.notifier);

  Future<Outcome<Household>> timeZone(String zone) => write(
    _ref,
    (api) => api.household.updateHousehold(body: UpdateHouseholdRequest(timeZone: zone)),
    after: (household) {
      // The household comes with the member: the new zone shows at once, and then the member is read again. Not over a
      // language that waits for the server: this copy has it, and would count as the server's word for it.
      final me = _ref.read(meProvider);
      if (household != null && me != null && PendingLanguageStore(_ref.read(deviceStorageProvider)).read() == null) {
        _session.updated(me.copyWith(household: household));
      }
      // The days of the tasks and the items move with the zone.
      unawaited(_session.refresh());
      final queries = _ref.read(queryHubProvider);
      for (final event in [LiveEvent.household, LiveEvent.tasks, LiveEvent.items]) {
        queries.event(event);
      }
    },
  );
}
