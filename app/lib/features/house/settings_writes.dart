import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/language.dart';
import '../../core/live/live_event.dart';
import '../../core/query/query_hub.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';

part 'settings_writes.g.dart';

/// Saves the household's time zone, and the member's own language and time format.
@Riverpod(keepAlive: true)
SettingsWrites settingsWrites(Ref ref) => SettingsWrites(ref);

class SettingsWrites {
  SettingsWrites(this._ref);
  final Ref _ref;

  /// The latest language that was pressed, and its number. An earlier answer does not take its place on screen.
  int _choice = 0;
  String _chosen = '';

  Session get _session => _ref.read(sessionProvider.notifier);
  CurrentLanguage get _language => _ref.read(currentLanguageProvider.notifier);

  Future<Outcome<Household>> timeZone(String zone) => write(
    _ref,
    (api) => api.household.updateHousehold(body: UpdateHouseholdRequest(timeZone: zone)),
    after: (_) {
      // The household comes with the member. The days of the tasks and the items move with the zone.
      unawaited(_session.refresh());
      final queries = _ref.read(queryHubProvider);
      for (final event in [LiveEvent.household, LiveEvent.tasks, LiveEvent.items]) {
        queries.event(event);
      }
    },
  );

  /// The language changes on screen at once. A refusal of the latest choice puts the account's language back, without a
  /// word. Without an answer the choice stays on this device.
  Future<void> language(String code) async {
    // The second press of a double click comes before the key is drawn lit.
    if (code == _ref.read(currentLanguageProvider).languageCode) return;
    final number = _choice += 1;
    _chosen = code;
    _language.choose(code);
    final outcome = await write(
      _ref,
      (api) => api.session.updateMe(body: UpdateMeRequest(language: Language.fromJson(code))),
      after: (me) {
        if (me == null) return;
        _session.updated(me);
        if (number != _choice) _language.choose(_chosen);
      },
    );
    if (outcome case Refused(status: _?) when number == _choice) {
      final account = _ref.read(sessionProvider).me?.member.language;
      if (account != null) _language.choose(account.toJson());
    }
  }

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
    ref.watch(sessionProvider.select((session) => session is SignedIn ? session.epoch : null));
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
