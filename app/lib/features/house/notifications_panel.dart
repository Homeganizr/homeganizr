import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../core/reminders/reminder.dart';
import '../../core/reminders/reminder_choices.dart';
import '../../design/design.dart';

/// "Notifications", on a phone or a tablet alone: what this device reminds the member of. The choices stay on the
/// device, so nothing here waits for the server.
class NotificationsPanel extends ConsumerStatefulWidget {
  const NotificationsPanel({super.key, required this.number, required this.device});

  final int number;
  final ReminderDevice device;

  @override
  ConsumerState<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends ConsumerState<NotificationsPanel> {
  final _asking = OnceGuard();

  /// The member may come back from the system's settings, where they allowed the app or not.
  late final _window = AppLifecycleListener(onResume: () => unawaited(_look()));

  /// A switch was refused just now.
  bool _refused = false;
  bool _allowed = true;

  @override
  void initState() {
    super.initState();
    _window;
    unawaited(_look());
  }

  @override
  void dispose() {
    _window.dispose();
    _asking.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final allowed = await widget.device.isAllowed();
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      if (allowed) _refused = false;
    });
  }

  void _change(ReminderChoices Function(ReminderChoices choices) change) =>
      ref.read(reminderSettingsProvider.notifier).change(change(ref.read(reminderSettingsProvider)));

  /// The system asks the member when the first switch goes on. After a refusal the switch stays off.
  void _switch(bool on, ReminderChoices Function(ReminderChoices choices) change) {
    if (!on) return _change(change);
    unawaited(
      _asking.run(() async {
        final allowed = await widget.device.isAllowed() || await widget.device.ask();
        if (!mounted) return;
        setState(() {
          _allowed = allowed;
          _refused = !allowed;
        });
        if (allowed) _change(change);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final choices = ref.watch(reminderSettingsProvider);
    final isClosed = _refused || (choices.any && !_allowed);
    return Panel(
      id: 'notifications',
      number: widget.number,
      title: texts.remindersTitle,
      child: ListenableBuilder(
        listenable: _asking,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ArcadeText(texts.remindersNote, style: context.type.bodyDim),
            const SizedBox(height: ArcadeSpace.s4),
            _Switch(
              id: 'reminders.tasks',
              label: texts.remindersTasks,
              note: texts.remindersTasksNote,
              value: choices.tasks,
              busy: _asking.busy,
              onChanged: (on) => _switch(on, (choices) => choices.copyWith(tasks: on)),
            ),
            const SizedBox(height: ArcadeSpace.s3),
            _Switch(
              id: 'reminders.morning',
              label: texts.remindersMorning,
              note: texts.remindersMorningNote,
              value: choices.morning,
              busy: _asking.busy,
              onChanged: (on) => _switch(on, (choices) => choices.copyWith(morning: on)),
            ),
            const SizedBox(height: ArcadeSpace.s3),
            _Switch(
              id: 'reminders.things',
              label: texts.remindersThings,
              note: texts.remindersThingsNote,
              value: choices.things,
              busy: _asking.busy,
              onChanged: (on) => _switch(on, (choices) => choices.copyWith(things: on)),
            ),
            NoteRegion(
              id: 'reminders',
              gap: ArcadeSpace.s3,
              child: isClosed ? Note(texts.remindersNotAllowed, look: NoteLook.field) : null,
            ),
            if (choices.morning || choices.things) ...[
              const SizedBox(height: ArcadeSpace.s4),
              Row(
                spacing: ArcadeSpace.s3,
                children: [
                  ExcludeSemantics(child: ArcadeText(texts.remindersHour, style: context.type.bodyStrong)),
                  Flexible(
                    child: ArcadeSelect(
                      id: 'reminders.hour',
                      label: texts.remindersHourLabel,
                      value: choices.hour,
                      options: [for (final hour in ReminderChoices.hours) SelectOption(hour, format.time(hour))],
                      onChanged: (hour) => _change((choices) => choices.copyWith(hour: hour)),
                    ),
                  ),
                ],
              ),
            ],
            if (choices.tasks || choices.morning) ...[
              const SizedBox(height: ArcadeSpace.s4),
              SegmentedControl(
                id: 'reminders.whose',
                legend: texts.remindersWhose,
                value: choices.whose.name,
                options: [
                  SegmentedOption(ReminderWhose.mineAndNobodys.name, texts.remindersMineAndNobodys),
                  SegmentedOption(ReminderWhose.mine.name, texts.remindersMine),
                  SegmentedOption(ReminderWhose.everyones.name, texts.remindersEveryones),
                ],
                onChanged: (whose) => _change((choices) => choices.copyWith(whose: ReminderWhose.values.byName(whose))),
              ),
            ],
            const SizedBox(height: ArcadeSpace.s4),
            ArcadeText(texts.remindersLimit, style: context.type.bodyDim),
          ],
        ),
      ),
    );
  }
}

/// A switch, and in one line what it brings.
class _Switch extends StatelessWidget {
  const _Switch({
    required this.id,
    required this.label,
    required this.note,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final String id;
  final String label;
  final String note;
  final bool value;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ArcadeToggle(id: id, label: label, value: value, busy: busy, onChanged: onChanged),
      ArcadeText(note, style: context.type.bodyDim),
    ],
  );
}
