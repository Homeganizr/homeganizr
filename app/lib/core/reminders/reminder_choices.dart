import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/device.dart';
import '../server/server_origin.dart';
import '../session/session.dart';

part 'reminder_choices.g.dart';

/// Whose tasks a member is reminded of.
enum ReminderWhose {
  mineAndNobodys,
  mine,
  everyones;

  bool matches({required String? assignee, required String own}) => switch (this) {
    mineAndNobodys => assignee == null || assignee == own,
    mine => assignee == own,
    everyones => true,
  };
}

/// What a member wants to be reminded of on this device. Everything is off at first.
@immutable
class ReminderChoices {
  const ReminderChoices({
    this.tasks = false,
    this.daily = false,
    this.things = false,
    this.hour = '08:00',
    this.whose = ReminderWhose.mineAndNobodys,
  });

  /// A task with a time of day, at that time.
  final bool tasks;

  /// One summary of the day, at [hour].
  final bool daily;

  /// Something new is in "Running low" or "Expiring soon", at [hour].
  final bool things;

  /// A full hour in the household's time zone, as the server writes a time.
  final String hour;
  final ReminderWhose whose;

  bool get any => tasks || daily || things;

  /// The 24 hours of a day.
  static final hours = [for (var hour = 0; hour < 24; hour++) '${'$hour'.padLeft(2, '0')}:00'];

  ReminderChoices copyWith({bool? tasks, bool? daily, bool? things, String? hour, ReminderWhose? whose}) =>
      ReminderChoices(
        tasks: tasks ?? this.tasks,
        daily: daily ?? this.daily,
        things: things ?? this.things,
        hour: hour ?? this.hour,
        whose: whose ?? this.whose,
      );

  @override
  bool operator ==(Object other) =>
      other is ReminderChoices &&
      other.tasks == tasks &&
      other.daily == daily &&
      other.things == things &&
      other.hour == hour &&
      other.whose == whose;

  @override
  int get hashCode => Object.hash(tasks, daily, things, hour, whose);
}

/// The choices as the device keeps them, with the member and the server that they belong to. It holds no name, no
/// title and no secret.
@immutable
class KeptReminders {
  const KeptReminders({required this.server, required this.member, required this.choices, this.signedIn = true});

  /// Where the device keeps them.
  static const key = 'homeganizr.reminders';

  /// Where the device keeps the last time that the app was in front, in milliseconds. It goes with the choices.
  static const seenKey = 'homeganizr.reminders.seen';

  /// Null for nothing, and for what cannot be read.
  static KeptReminders? read(String? text) {
    if (text == null) return null;
    try {
      if (jsonDecode(text)
          case {
            'server': final String server,
            'member': final String member,
            'signed_in': final bool signedIn,
            'tasks': final bool tasks,
            'daily': final bool daily,
            'things': final bool things,
            'hour': final String hour,
            'whose': final String whose,
          }
          when ReminderChoices.hours.contains(hour)) {
        return KeptReminders(
          server: server,
          member: member,
          signedIn: signedIn,
          choices: ReminderChoices(
            tasks: tasks,
            daily: daily,
            things: things,
            hour: hour,
            whose: ReminderWhose.values.byName(whose),
          ),
        );
      }
    } on Object {
      // Not what this app writes.
    }
    return null;
  }

  /// Whether what the device holds is still for the member who chose it: also once the session has ended by itself.
  static bool waitForMember(String? text) => read(text)?.choices.any ?? false;

  final String server;
  final String member;

  /// False once the session has ended by itself. The choices then wait for the same member, and nobody is reminded.
  final bool signedIn;
  final ReminderChoices choices;

  bool belongsTo({required String? server, required String member}) => this.server == server && this.member == member;

  String write() => jsonEncode({
    'server': server,
    'member': member,
    'signed_in': signedIn,
    'tasks': choices.tasks,
    'daily': choices.daily,
    'things': choices.things,
    'hour': choices.hour,
    'whose': choices.whose.name,
  });
}

/// The choices of the member who is signed in. The server does not know them.
@Riverpod(keepAlive: true)
class ReminderSettings extends _$ReminderSettings {
  @override
  ReminderChoices build() {
    final member = ref.watch(sessionProvider.select((session) => session.me?.member.id));
    final server = ref.watch(serverOriginProvider);
    final kept = KeptReminders.read(ref.watch(deviceStorageProvider).read(KeptReminders.key));
    if (member == null || kept == null || !kept.belongsTo(server: server, member: member)) {
      return const ReminderChoices();
    }
    return kept.choices;
  }

  /// Keeps [choices] on this device. Nobody is signed in: nothing changes.
  void change(ReminderChoices choices) {
    // Not `meProvider`: while the session changes, that one still has the member before.
    final member = ref.read(sessionProvider).me?.member.id;
    final server = ref.read(serverOriginProvider);
    if (member == null || server == null) return;
    ref
        .read(deviceStorageProvider)
        .write(KeptReminders.key, KeptReminders(server: server, member: member, choices: choices).write());
    state = choices;
  }
}
