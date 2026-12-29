import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What the device remembers of its notifications, so that it says nothing twice. It holds identifiers and times, and
/// no name.
@immutable
class ReminderNote {
  const ReminderNote({this.sent = const {}, this.told = const {}, this.next});

  /// An empty one for nothing, and for what cannot be read.
  factory ReminderNote.read(String? text) {
    if (text == null) return const ReminderNote();
    try {
      if (jsonDecode(text) case {
        'sent': final Map<String, Object?> sent,
        'told': final List<Object?> told,
        'next': final Map<String, Object?>? next,
      }) {
        return ReminderNote(
          sent: {for (final MapEntry(:key, :value) in sent.entries) int.parse(key): _time(value)},
          told: told.cast<String>().toSet(),
          next: next == null ? null : (at: _time(next['at']), ids: (next['ids']! as List).cast<String>().toSet()),
        );
      }
    } on Object {
      // Not what this app writes.
    }
    return const ReminderNote();
  }

  static DateTime _time(Object? value) => DateTime.fromMillisecondsSinceEpoch(value! as int);

  /// The time of each notification, by its id: of what was sent, and of what waits.
  final Map<int, DateTime> sent;

  /// The things on the two lists that the device has spoken of.
  final Set<String> told;

  /// The notification about things that waits, and what the device has spoken of once it has come.
  final ({DateTime at, Set<String> ids})? next;

  /// [told] at the moment [now].
  Set<String> toldAt(DateTime now) => switch (next) {
    final next? when !next.at.isAfter(now) => next.ids,
    _ => told,
  };

  String write() => jsonEncode({
    'sent': {for (final MapEntry(:key, :value) in sent.entries) '$key': value.millisecondsSinceEpoch},
    'told': [...told],
    'next': switch (next) {
      null => null,
      final next => {
        'at': next.at.millisecondsSinceEpoch,
        'ids': [...next.ids],
      },
    },
  });
}
