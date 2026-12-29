import 'dart:convert';

import '../report_error.dart';
import 'reminder.dart';
import 'reminder_plan.dart';

/// Brings what waits on the device in line with a plan. One change after the other, and only the last plan counts.
class ReminderSchedule {
  ReminderSchedule(this._device, this._now);

  /// iOS keeps 64 for an app and forgets the others by itself. The nearest are the ones to keep.
  static const most = 60;

  /// How long a sent notification is remembered. Its day is over by then, and is not planned any more.
  static const _remembered = Duration(days: 3);

  final ReminderDevice _device;
  final DateTime Function() _now;
  Future<void> _last = Future.value();
  int _turn = 0;

  Future<void> put(ReminderPlan plan) {
    final turn = ++_turn;
    bool isLast() => turn == _turn;
    return _then(() async => isLast() ? await _put(plan, isLast) : null);
  }

  /// Takes everything back, and forgets what was sent. It is never left out, whatever is asked for after it.
  Future<void> clear() {
    _turn += 1;
    return _then(() async {
      await _device.cancelAll();
      await _device.keepNote(null);
    });
  }

  Future<void> _then(Future<void> Function() work) =>
      _last = _last.then((_) => work()).then((_) {}, onError: (Object error) => reportError(error, 'reminders'));

  Future<void> _put(ReminderPlan plan, bool Function() isLast) async {
    final now = _now();
    bool speaksFor(int id) => plan.kinds.contains(Reminder.kindOf(id));
    final waiting = await _device.waiting();
    final sent = _read(await _device.note());
    // A task moved to a later time, or a summary to a later hour, is not said a second time. What still waits was not
    // said: Android can take a while after the time.
    bool isSaid(int id) => sent[id]?.isAfter(now) == false && !waiting.containsKey(id);
    final others = [
      for (final id in waiting.keys)
        if (!speaksFor(id)) id,
    ];
    final wanted = {
      for (final reminder in [
        for (final one in plan.reminders)
          if (one.at.isAfter(now) && !isSaid(one.id)) one,
      ]..sort((a, b) => a.at.compareTo(b.at)))
        reminder.id: reminder,
    };
    wanted.removeWhere((id, _) => !wanted.keys.take(most - others.length).contains(id));

    final chosen = wanted.values.toList();

    final current = {for (final one in plan.reminders) one.id: one};
    for (final id in await _device.shown()) {
      if (speaksFor(id) && !current.containsKey(id)) await _device.cancel(id);
    }
    for (final MapEntry(key: id, value: mark) in waiting.entries) {
      if (!speaksFor(id)) continue;
      final next = wanted[id] ?? current[id];
      final isSame = next != null && mark == markOf(next);
      if (isSame && (wanted.containsKey(id) || !next.at.isAfter(now))) {
        // Its time has come, and the system is about to show it: it stays too.
        wanted.remove(id);
      } else if (!wanted.containsKey(id)) {
        await _device.cancel(id);
      }
    }
    if (!isLast()) return;
    // Before the first of them is scheduled: whatever happens then, nothing is said twice.
    await _device.keepNote(
      _write({
        for (final MapEntry(key: id, value: at) in sent.entries)
          if (!at.isAfter(now) && now.difference(at) < _remembered || others.contains(id)) id: at,
        for (final one in chosen) one.id: one.at,
      }),
    );
    for (final reminder in wanted.values) {
      if (!isLast()) return;
      // The system refuses a time that has passed, and planning takes a moment.
      if (reminder.at.isAfter(_now())) await _device.schedule(reminder);
    }
  }

  static Map<int, DateTime> _read(String? text) {
    try {
      if (text != null && jsonDecode(text) is Map<String, Object?>) {
        return {
          for (final MapEntry(:key, :value) in (jsonDecode(text) as Map<String, Object?>).entries)
            int.parse(key): DateTime.fromMillisecondsSinceEpoch(value! as int),
        };
      }
    } on Object {
      // Not what this app writes.
    }
    return const {};
  }

  static String _write(Map<int, DateTime> sent) =>
      jsonEncode({for (final MapEntry(:key, :value) in sent.entries) '$key': value.millisecondsSinceEpoch});
}
