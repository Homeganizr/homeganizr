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

/// Saves the household's time zone, and the member's own time format. The language is `Session.chooseLanguage`.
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

  Future<Outcome<Me>> timeFormat(TimeFormat format) => write(
    _ref,
    (api) => api.session.updateMe(body: UpdateMeRequest(timeFormat: format)),
    after: (me) => me == null ? null : _session.updated(me),
  );
}

/// The save of the time format. It belongs to the session, not to the screen: leaving House and coming back shows it
/// still busy, or why it was refused. [words] are the server's own, if it gave any.
typedef TimeFormatSaveState = ({bool busy, bool failed, String? words});

@Riverpod(keepAlive: true)
class TimeFormatSave extends _$TimeFormatSave {
  static const TimeFormatSaveState _idle = (busy: false, failed: false, words: null);

  @override
  TimeFormatSaveState build() {
    ref.watch(sessionNumberProvider);
    return _idle;
  }

  /// One press, one request: nothing happens while one is on its way.
  Future<void> choose(TimeFormat format) async {
    if (state.busy) return;
    state = (busy: true, failed: false, words: null);
    switch (await ref.read(settingsWritesProvider).timeFormat(format)) {
      case Done():
        state = _idle;
      case Refused(:final words):
        state = (busy: false, failed: true, words: words);
      // Another session has begun with a state of its own.
      case Dropped():
    }
  }
}
