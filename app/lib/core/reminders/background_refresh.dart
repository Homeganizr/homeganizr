import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../api/server_message.dart';
import '../device/device.dart';
import '../format/format.dart';
import '../household/household_clock.dart';
import '../l10n/l10n.dart';
import '../l10n/language.dart';
import '../server/server_feature.dart';
import '../server/server_origin.dart';
import 'reminder.dart';
import 'reminder_choices.dart';
import 'reminder_plan.dart';
import 'reminder_reads.dart';
import 'reminder_schedule.dart';

/// Reads the server once and plans the notifications again, while the app itself may be open, asleep or gone.
///
/// The app can sign out, or change the choices, at any moment meanwhile. So what the disk holds is looked at again
/// before and after the plan is put in place, and a plan that is not wanted any more is taken back.
class BackgroundRefresh {
  BackgroundRefresh(this._container, this._device, {required this.keptNow, required this.seenNow});

  /// How long it goes on after the member last had the app in front. Each read counts as a use of the session, so without
  /// an end a phone that nobody opens would stay signed in.
  static const patience = Duration(days: 7);

  final ProviderContainer _container;
  final ReminderDevice _device;

  /// What the disk holds of [KeptReminders] at this moment.
  final Future<String?> Function() keptNow;

  /// And of [KeptReminders.seenKey].
  final Future<String?> Function() seenNow;

  /// What the disk held when the plan was made.
  String? _planned;
  bool _isStopped = false;

  late final _schedule = ReminderSchedule(_device, _container.read(deviceTimeProvider).now);

  Future<void> run() async {
    // Again when the member changed the choices meanwhile.
    for (var tries = 0; tries < 3 && !_isStopped; tries++) {
      final text = _planned = await keptNow();
      final kept = KeptReminders.read(text);
      if (kept == null || !kept.signedIn || !kept.choices.any) {
        await _takeBack();
        if (await keptNow() != text) continue;
        return _device.endRefreshInBackground();
      }
      final seen = DateTime.fromMillisecondsSinceEpoch(int.tryParse(await seenNow() ?? '') ?? 0);
      if (_container.read(deviceTimeProvider).now().difference(seen) > patience) return;
      final plan = await _plan(kept);
      if (plan == null || _isStopped) return;
      if (await keptNow() != text) continue;
      await _schedule.put(plan);
      if (await keptNow() == text) return;
    }
    if (!_isStopped) await _takeBack();
  }

  Future<void> _takeBack() async => _schedule.clear(forget: !KeptReminders.waitForMember(await keptNow()));

  /// The system ends the refresh now. What it has planned for choices that are gone is taken back first.
  Future<void> stop() async {
    _isStopped = true;
    if (_planned != null && await keptNow() != _planned) await _takeBack();
  }

  /// The refresh starts with nothing in memory, so it asks for the server's health first, as the app does at its start.
  /// A server that is too old for the app gets no other question, and what was planned stays.
  Future<bool> _serverIsTooOld(HomeganizrApi api) async {
    try {
      await api.system.getHealth();
    } on NoAnswer {
      rethrow;
    } on Object {
      // The version was read all the same, if there is one: see `ServerTooOld`. Without one, the server counts as new
      // enough, as everywhere.
    }
    return _container.read(serverTooOldProvider) != null;
  }

  /// Null when nothing is to be planned: everything is taken back then, or stays because the server gave no answer.
  Future<ReminderPlan?> _plan(KeptReminders kept) async {
    final origin = _container.read(serverOriginProvider);
    // The phone was not unlocked since it started, so its server cannot be read.
    if (origin == null) return null;
    final choices = kept.choices;
    final api = _container.read(apiProvider);
    try {
      if (await _serverIsTooOld(api)) return null;
      final me = await api.session.getMe();
      if (!kept.belongsTo(server: origin, member: me.member.id)) {
        await _schedule.clear(forget: true);
        return null;
      }
      final language = startLanguage(me.member.language.toJson(), const []);
      return planReminders(
        choices: choices,
        me: me,
        texts: lookupAppLocalizations(language),
        format: Format(language.languageCode, timeFormat: me.member.timeFormat),
        clock: HouseholdClock(me.household.timeZone, _container.read(zoneOffsetProvider)),
        now: _container.read(deviceTimeProvider).now(),
        tasks: choices.tasks || choices.daily ? await readReminderTasks(api) : null,
        things: choices.things ? await readReminderThings(api, now: _container.read(deviceTimeProvider).now()) : null,
      );
    } on ServerMessage catch (refusal) {
      if (refusal.code == 'not_signed_in') await _takeBack();
      return null;
    } on RequestFailure {
      return null;
    }
  }
}
