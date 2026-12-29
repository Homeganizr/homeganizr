import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api.dart';
import '../api/server_message.dart';
import '../device/device.dart';
import '../format/format.dart';
import '../household/household_clock.dart';
import '../l10n/l10n.dart';
import '../l10n/language.dart';
import '../server/server_origin.dart';
import 'reminder.dart';
import 'reminder_choices.dart';
import 'reminder_plan.dart';
import 'reminder_reads.dart';
import 'reminder_schedule.dart';

/// Reads the server once and plans the notifications again, while the app itself may be open, asleep or gone.
///
/// The app can sign out, or change the choices, at any moment meanwhile. So what the disk holds is looked at again after
/// the plan is in place, and a plan that is not wanted any more is taken back.
class BackgroundRefresh {
  BackgroundRefresh(this._container, this._device, {required this.keptNow});

  final ProviderContainer _container;
  final ReminderDevice _device;

  /// What the disk holds of [KeptReminders] at this moment.
  final Future<String?> Function() keptNow;

  late final _schedule = ReminderSchedule(_device, _container.read(deviceTimeProvider).now);

  Future<void> run() async {
    // A second time when the member changed the choices meanwhile.
    for (var tries = 0; tries < 3; tries++) {
      final text = await keptNow();
      final plan = await _plan(KeptReminders.read(text));
      if (plan == null) return;
      await _schedule.put(plan);
      if (await keptNow() == text) return;
    }
    await _schedule.clear();
  }

  /// Null when nothing is to be planned: everything is taken back then, or stays because the server gave no answer.
  Future<ReminderPlan?> _plan(KeptReminders? kept) async {
    final origin = _container.read(serverOriginProvider);
    if (kept == null || !kept.signedIn || !kept.choices.any) {
      await _schedule.clear();
      return null;
    }
    // The phone was not unlocked since it started, so its server cannot be read.
    if (origin == null) return null;
    final choices = kept.choices;
    final api = _container.read(apiProvider);
    try {
      final me = await api.session.getMe();
      if (!kept.belongsTo(server: origin, member: me.member.id)) {
        await _schedule.clear();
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
        tasks: choices.tasks || choices.morning ? await readReminderTasks(api) : null,
        things: choices.things ? await readReminderThings(api) : null,
      );
    } on ServerMessage catch (refusal) {
      if (refusal.code == 'not_signed_in') await _schedule.clear();
      return null;
    } on RequestFailure {
      return null;
    }
  }
}
