import 'package:flutter/foundation.dart';

/// The kinds of notification. The place in this list is part of a [Reminder.id], so only add at the end.
enum ReminderKind { task, morning, things }

/// One notification: what it says, when, and the address that it opens.
@immutable
class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.channel,
    required this.title,
    required this.body,
    required this.opens,
  });

  /// The same for the same thing, however often it is planned: a new plan then takes the place of the old one.
  /// [subject] names it within its kind.
  static int idOf(ReminderKind kind, String subject) {
    var hash = 7;
    for (final unit in subject.codeUnits) {
      hash = (hash * 31 + unit) & _subjects;
    }
    return kind.index * (_subjects + 1) + hash;
  }

  static const _subjects = 0x0fffffff;

  static ReminderKind? kindOf(int id) => ReminderKind.values.elementAtOrNull(id ~/ (_subjects + 1));

  final int id;
  final DateTime at;

  /// How the system's own settings name this kind of notification.
  final String channel;
  final String title;
  final String body;
  final String opens;

  ReminderKind get kind => kindOf(id)!;
}

/// What the device does for the reminders: a phone or a tablet. A test replaces it.
abstract interface class ReminderDevice {
  /// Calls [onTap] with the address of each notification that is tapped, also of the one that started the app.
  Future<void> open(void Function(String address) onTap);

  /// Whether the system lets the app notify.
  Future<bool> isAllowed();

  /// Asks for the permission. The system shows its question once: after a refusal, this answers false at once.
  Future<bool> ask();

  /// What waits for its time: an id, and a mark that is the same as long as nothing about it has changed.
  Future<Map<int, String>> waiting();

  /// The ids of what is shown and was not put away yet.
  Future<Set<int>> shown();

  Future<void> schedule(Reminder reminder);

  /// Takes it back, whether it waits or is shown.
  Future<void> cancel(int id);

  /// Takes everything back. What the app has stored until now is on the disk first, so that a refresh in the
  /// background finds it.
  Future<void> cancelAll();

  /// What [keepNote] kept, read from the disk: a refresh in the background writes it too.
  Future<String?> note();
  Future<void> keepNote(String? text);

  /// Has the system wake the app now and then to read again. Once is enough: another call changes nothing.
  Future<void> refreshInBackground();

  /// Ends [refreshInBackground]. Only the refresh itself may ask for it, when it has nothing left to do: Android stops a
  /// refresh that runs, and that one could then not take back what it has planned.
  Future<void> endRefreshInBackground();
}

/// The mark of a [reminder] that waits: see [ReminderDevice.waiting].
String markOf(Reminder reminder) =>
    '${reminder.at.millisecondsSinceEpoch}\n${reminder.opens}\n${reminder.title}\n${reminder.body}';
