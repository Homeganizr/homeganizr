import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect, ProviderSubscription;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/device.dart';
import '../device/window.dart';
import '../format/format.dart';
import '../household/household_clock.dart';
import '../l10n/l10n.dart';
import '../l10n/language.dart';
import '../report_error.dart';
import '../routing/return_path.dart';
import '../routing/router.dart';
import '../server/server_origin.dart';
import '../session/session.dart';
import 'reminder.dart';
import 'reminder_choices.dart';
import 'reminder_plan.dart';
import 'reminder_reads.dart';
import 'reminder_schedule.dart';

part 'reminders.g.dart';

/// The notifications of a phone or a tablet. Null in a browser, which has none: no setting shows there, and nothing is
/// read for them. `main` puts the device here.
@Riverpod(keepAlive: true)
ReminderDevice? reminderDevice(Ref ref) => null;

/// Keeps the notifications of the device in line with what the app reads, while the member has a switch on. The server
/// sends none. `HomeganizrApp` starts it.
///
/// - Every fresh read, and every change of the choices, the language or the time format, plans them again. The queries
///   read when the app comes to the front, after a live event and when the day turns.
/// - A session that ends takes all of them back. After "Sign out", with another server and with another member, the
///   choices go too, with what was said about the things. A refresh in the background finds nothing wanted then, and ends itself.
/// - Without an answer from the server, what was planned stays.
@Riverpod(keepAlive: true)
void reminders(Ref ref) {
  final device = ref.watch(reminderDeviceProvider);
  if (device == null) return;
  final storage = ref.watch(deviceStorageProvider);
  final time = ref.watch(deviceTimeProvider);
  final schedule = ReminderSchedule(device, time.now);
  unawaited(
    device
        .open((address) => ref.read(routerProvider).go(returnPath(address)))
        .onError((error, _) => reportError(error!, 'reminders')),
  );

  /// The refresh in the background ends some days after the member last had the app in front.
  void seen() {
    if (!ref.read(reminderSettingsProvider).any) return;
    storage.write(KeptReminders.seenKey, '${time.now().millisecondsSinceEpoch}');
  }

  ref.onDispose(ref.read(watchWindowProvider)(seen));

  ProviderSubscription<Object?>? tasks;
  ProviderSubscription<Object?>? things;

  void plan() {
    // Not `meProvider`: while the session changes, that one still has the member before.
    final me = ref.read(sessionProvider).me;
    final choices = ref.read(reminderSettingsProvider);
    if (me == null) return;
    final language = ref.read(currentLanguageProvider);
    unawaited(
      schedule.put(
        planReminders(
          choices: choices,
          me: me,
          texts: lookupAppLocalizations(language),
          format: Format(language.languageCode, timeFormat: me.member.timeFormat),
          clock: HouseholdClock(me.household.timeZone, ref.read(zoneOffsetProvider)),
          now: time.now(),
          tasks: tasks == null ? null : ref.read(tasksToRemindProvider).data,
          things: things == null ? null : ref.read(thingsToRemindProvider).data,
        ),
      ),
    );
  }

  /// Reads what the switches need, and nothing else.
  void follow() {
    final choices = ref.read(reminderSettingsProvider);
    if (choices.tasks || choices.daily) {
      tasks ??= ref.listen(tasksToRemindProvider.select((answer) => answer.data), (_, data) {
        if (data != null) plan();
      });
    } else {
      tasks?.close();
      tasks = null;
    }
    if (choices.things) {
      things ??= ref.listen(thingsToRemindProvider.select((answer) => answer.data), (_, data) {
        if (data != null) plan();
      });
    } else {
      things?.close();
      things = null;
    }
    if (choices.any) {
      seen();
      unawaited(device.refreshInBackground().onError((error, _) => reportError(error!, 'reminders')));
    }
    plan();
  }

  void settle() {
    if (!ref.mounted) return;
    final session = ref.read(sessionProvider);
    final server = ref.read(serverOriginProvider);
    final kept = KeptReminders.read(storage.read(KeptReminders.key));
    final foreign = switch (session) {
      _ when kept == null => false,
      _ when kept.server != server => true,
      SessionUnknown() => false,
      SignedOut(:final onPurpose) => onPurpose,
      NotSetUp() => true,
      SignedIn(:final me) => me.member.id != kept.member,
    };
    if (foreign) {
      storage
        ..remove(KeptReminders.key)
        ..remove(KeptReminders.seenKey);
      ref.invalidate(reminderSettingsProvider);
    }
    if (foreign || session is SignedOut || session is NotSetUp) {
      // A refresh in the background that is on its way finds this, and takes back what it has planned meanwhile.
      if (!foreign && kept != null && kept.signedIn) {
        storage.write(
          KeptReminders.key,
          KeptReminders(server: kept.server, member: kept.member, choices: kept.choices, signedIn: false).write(),
        );
      }
      unawaited(schedule.clear(forget: foreign || kept == null));
    }
    if (session is! SignedIn) return;
    if (!foreign && kept != null && !kept.signedIn) ref.read(reminderSettingsProvider.notifier).change(kept.choices);
    follow();
  }

  ref
    ..listen(serverOriginProvider, (_, _) => settle())
    ..listen(sessionProvider.select((session) => (session.runtimeType, session is SignedIn ? session.epoch : null)), (
      _,
      _,
    ) {
      settle();
    })
    ..listen(reminderSettingsProvider, (_, _) => follow())
    ..listen(currentLanguageProvider, (_, _) => plan())
    ..listen(meProvider, (_, _) => plan());
  // A provider may not change another one while it is built.
  scheduleMicrotask(settle);
}
