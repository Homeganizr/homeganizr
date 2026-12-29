import '../report_error.dart';
import 'reminder.dart';
import 'reminder_note.dart';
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

  /// Takes everything back. It is never left out, whatever is asked for after it. Without [forget] the device still
  /// knows which things it has spoken of, for the same member.
  Future<void> clear({required bool forget}) {
    _turn += 1;
    return _then(() async {
      await _device.cancelAll();
      final told = forget ? const <String>{} : ReminderNote.read(await _device.note()).toldAt(_now());
      await _device.keepNote(told.isEmpty ? null : ReminderNote(told: told).write());
    });
  }

  Future<void> _then(Future<void> Function() work) =>
      _last = _last.then((_) => work()).then((_) {}, onError: (Object error) => reportError(error, 'reminders'));

  Future<void> _put(ReminderPlan plan, bool Function() isLast) async {
    final now = _now();
    final waiting = await _device.waiting();
    final shown = await _device.shown();
    final note = ReminderNote.read(await _device.note());
    final sent = note.sent;
    // The app and the refresh in the background share the note alone. What one of them read before the other did would
    // take away what is new since. A clock that was put back does not count.
    final readAt = note.readAt;
    final isOld = readAt != null && !readAt.isAfter(now) && (plan.things?.readAt.isBefore(readAt) ?? false);
    final isAboutThings = plan.kinds.contains(ReminderKind.things) && !isOld;
    bool speaksFor(int id) => switch (Reminder.kindOf(id)) {
      ReminderKind.things => isAboutThings,
      final kind => plan.kinds.contains(kind),
    };
    bool hasCome(int id) => sent[id]?.isAfter(now) == false;
    // A task moved to a later time, or a summary to a later hour, is not said a second time. What still waits was not
    // said: Android can take a while after the time.
    bool isSaid(int id) => hasCome(id) && !waiting.containsKey(id);

    final (:told, :news) = isAboutThings ? await _look(plan.things, note, now) : (told: note.told, news: null);
    // The last one about things stays, on its way or shown, as long as something it spoke of is on a list.
    final lastOfThings = told.isEmpty ? null : _lastOfThings({...shown, ...waiting.keys.where(hasCome)}, sent, now);

    final others = [
      for (final id in waiting.keys)
        if (!speaksFor(id)) id,
    ];
    final wanted = {
      for (final reminder in [
        for (final one in [...plan.reminders, ?news])
          if (one.at.isAfter(now) && !isSaid(one.id)) one,
      ]..sort((a, b) => a.at.compareTo(b.at)))
        reminder.id: reminder,
    };
    wanted.removeWhere((id, _) => !wanted.keys.take(most - others.length).contains(id));

    final chosen = wanted.values.toList();

    final current = {for (final one in plan.reminders) one.id: one};
    for (final id in shown) {
      if (id != lastOfThings && speaksFor(id) && !current.containsKey(id)) await _device.cancel(id);
    }
    for (final MapEntry(key: id, value: mark) in waiting.entries) {
      if (!speaksFor(id) || id == lastOfThings) continue;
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
      ReminderNote(
        sent: {
          for (final MapEntry(key: id, value: at) in sent.entries)
            if (!at.isAfter(now) && now.difference(at) < _remembered || others.contains(id)) id: at,
          for (final one in chosen) one.id: one.at,
        },
        readAt: isAboutThings ? plan.things?.readAt : note.readAt,
        told: told,
        next: !isAboutThings
            ? note.next
            : news != null && chosen.contains(news)
            ? (at: news.at, ids: {...told, ...plan.things!.all})
            : null,
      ).write(),
    );
    for (final reminder in wanted.values) {
      if (!isLast()) return;
      // The system refuses a time that has passed, and planning takes a moment.
      if (reminder.at.isAfter(_now())) await _device.schedule(reminder);
    }
  }

  /// What the device has spoken of and is still on a list, and the notification about what is new there. Null for
  /// [found]: the member wants none, and the device forgets.
  Future<({Set<String> told, Reminder? news})> _look(FoundThings? found, ReminderNote note, DateTime now) async {
    if (found == null) return (told: const <String>{}, news: null);
    // A device that may not notify has said nothing.
    final spoken = await _device.isAllowed() ? note.toldAt(now) : note.told;
    // What has left a list is new when it comes back.
    final told = {...spoken}..removeWhere(found.hasLeft);
    bool isNew(String id) => !told.contains(id);
    if (!found.all.any(isNew)) return (told: told, news: null);
    // At most one on a day.
    final free = found
        .remindersFor(low: found.low.any(isNew), expiring: found.expiring.any(isNew))
        .where((one) => one.at.isAfter(now) && (note.sent[one.id]?.isAfter(now) ?? true));
    return (told: told, news: free.firstOrNull);
  }

  static int? _lastOfThings(Set<int> ids, Map<int, DateTime> sent, DateTime now) {
    int? last;
    // The time of an old one is forgotten.
    int timeOf(int id) => sent[id]?.millisecondsSinceEpoch ?? 0;
    for (final id in ids) {
      if (Reminder.kindOf(id) != ReminderKind.things || (sent[id]?.isAfter(now) ?? false)) continue;
      if (last == null || timeOf(id) > timeOf(last)) last = id;
    }
    return last;
  }
}
