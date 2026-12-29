import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/reminders/reminder_choices.dart';

import '../support.dart';

void main() {
  const choices = ReminderChoices(tasks: true, hour: '07:00', whose: ReminderWhose.everyones);
  const kept = KeptReminders(server: homeOrigin, member: 'sam', choices: choices);

  test('what the device keeps can be read again, and anything else counts as nothing', () {
    final read = KeptReminders.read(kept.write())!;
    expect((read.server, read.member, read.signedIn, read.choices), (homeOrigin, 'sam', true, choices));
    for (final broken in [
      null,
      '',
      '{}',
      '[]',
      kept.write().replaceAll('07:00', '07:30'),
      kept.write().replaceAll('everyones', 'nobodys'),
      kept.write().replaceAll('"tasks":true', '"tasks":1'),
    ]) {
      expect(KeptReminders.read(broken), isNull, reason: broken);
    }
  });

  coreTest('all off at first; a choice is kept for this member on this server alone', (core) async {
    final read = core.show(reminderSettingsProvider).read;
    core.container.read(reminderSettingsProvider.notifier).change(choices);
    expect(core.storage.values, isEmpty, reason: 'nobody is signed in');
    await core.open(me: member());
    expect(read(), const ReminderChoices());
    expect(read().any, isFalse);
    expect((read().hour, read().whose), ('08:00', ReminderWhose.mineAndNobodys));
    core.container.read(reminderSettingsProvider.notifier).change(choices);
    expect(read(), choices);
    expect(core.storage.values, contains(KeptReminders.key));
    // The device gets it, and the server hears nothing of it.
    expect(core.server.requests.where((request) => !request.startsWith('GET ')), isEmpty);
  });

  for (final (whose, own, nobodys, others) in [
    (ReminderWhose.mineAndNobodys, true, true, false),
    (ReminderWhose.mine, true, false, false),
    (ReminderWhose.everyones, true, true, true),
  ]) {
    test('${whose.name} matches the right tasks', () {
      expect(whose.matches(assignee: 'sam', own: 'sam'), own);
      expect(whose.matches(assignee: null, own: 'sam'), nobodys);
      expect(whose.matches(assignee: 'noor', own: 'sam'), others);
    });
  }
}
