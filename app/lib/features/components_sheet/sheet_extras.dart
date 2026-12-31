import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/device/time_zones.dart';
import '../../design/design.dart';
import 'sheet_basics.dart';
import 'sheet_forms.dart';
import 'sheet_parts.dart';
import 'sheet_rows.dart';

/// The widgets and the states that came after the first groups: busy, dates, pictures and more.
List<Spec> extraSpecs(BuildContext context) => [
  Spec(
    id: 'busy',
    title: 'Busy',
    note:
        'A control whose request is on its way. It looks switched off, keeps the focus and does nothing; what is chosen '
        'stays lit. Press “Save task”: it is busy for two seconds, and a second press does nothing.',
    children: [
      const Specimen(
        onPage: true,
        child: States(
          children: [
            ('Try it', _TryBusy()),
            ('Button', ArcadeButton(id: 'busy', label: 'Save task', busy: true, onPressed: _nothing)),
            (
              'Checkbox',
              Bleed(
                by: EdgeInsets.all(ArcadeCheckbox.inset),
                child: ArcadeCheckbox(id: 'busy', label: 'Example, busy', checked: false, busy: true, onChanged: _drop),
              ),
            ),
            ('Toggle', ArcadeToggle(id: 'busy', label: 'Agent access', value: true, busy: true, onChanged: _drop)),
            (
              'Select',
              ArcadeSelect(
                id: 'busy',
                label: 'Room',
                value: 'Garage',
                busy: true,
                onChanged: _dropText,
                options: [SelectOption('Garage')],
              ),
            ),
          ],
        ),
      ),
      Specimen(
        after: true,
        child: TwoColumns(
          children: [
            SegmentedControl(
              id: 'busy',
              legend: 'Segmented control',
              value: 'mine',
              busy: true,
              onChanged: _dropText,
              options: const [
                SegmentedOption('all', 'Everyone'),
                SegmentedOption('mine', 'Mine'),
                SegmentedOption('sam', 'Sam'),
              ],
            ),
            const ArcadeTextInput(id: 'busy', label: 'Text input', initialValue: 'Clean gutters', busy: true),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'more-fields',
    title: 'More fields',
    note: 'A field with an error, a password with its key, a search field, the title of a task, and a time zone.',
    children: [
      Specimen(
        child: TwoColumns(
          children: [
            const ArcadeTextInput(
              id: 'error',
              label: 'Email',
              initialValue: 'sam@example',
              keyboardType: TextInputType.emailAddress,
              error: 'This does not look like an email address.',
            ),
            const _Password(),
            const ArcadeTextInput(
              id: 'find',
              label: 'Find',
              pixelLabel: true,
              prefix: ArcadeIcons.search,
              placeholder: 'A word from the title',
            ),
            const ArcadeTextInput(
              id: 'task-title',
              label: 'Task',
              look: TextInputLook.title,
              initialValue: 'Water the fiddle-leaf',
            ),
            Held<String>(
              initial: 'Europe/Paris',
              builder: (value, set) => TimeZonePicker(
                label: 'Time zone',
                searchLabel: 'Search time zones',
                noMatch: 'No time zone matches.',
                matches: zoneMatches,
                value: value,
                onChanged: set,
                zones: const [
                  'Africa/Nairobi',
                  'America/Los_Angeles',
                  'America/Montreal',
                  'America/New_York',
                  'Asia/Tokyo',
                  'Australia/Sydney',
                  'Europe/London',
                  'Europe/Madrid',
                  'Europe/Paris',
                  'Pacific/Auckland',
                ],
              ),
            ),
            TimeZoneRow(
              'Your days follow',
              strong: 'Paris',
              action: ArcadeButton(
                id: 'zone.change',
                label: 'Change',
                tallTarget: true,
                size: ButtonSize.sm,
                onPressed: () {},
              ),
            ),
          ],
        ),
      ),
    ],
  ),
  formSpec(),
  Spec(
    id: 'more-choices',
    title: 'More choices',
    note: 'Keys with an example, keys that share the width, and a row of filter keys too long for its place.',
    children: [
      Specimen(
        child: TwoColumns(
          children: [
            Held<String>(
              initial: 'h12',
              builder: (value, set) => SegmentedControl(
                id: 'time-format',
                legend: 'Time format',
                value: value,
                onChanged: set,
                options: const [
                  SegmentedOption('h12', '12-hour', example: '8:30 PM'),
                  SegmentedOption('h24', '24-hour', example: '20:30'),
                ],
              ),
            ),
            Held<String>(
              initial: 'day',
              builder: (value, set) => SegmentedControl(
                id: 'when',
                legend: 'Same width',
                look: SegmentedLook.fill,
                value: value,
                onChanged: set,
                options: const [
                  SegmentedOption('day', 'On a day'),
                  SegmentedOption('by', 'By a day'),
                  SegmentedOption('none', 'No date'),
                ],
              ),
            ),
            Held<String>(
              initial: 'en',
              builder: (value, set) => LanguageKeys(legend: 'Language', small: true, value: value, onChanged: set),
            ),
            Held<String>(
              initial: 'any',
              builder: (value, set) => SegmentedControl(
                id: 'rooms-long',
                legend: 'More than fits',
                small: true,
                scroll: true,
                value: value,
                onChanged: set,
                options: const [
                  SegmentedOption('any', 'Any room'),
                  SegmentedOption('garage', 'Garage'),
                  SegmentedOption('attic', 'Attic'),
                  SegmentedOption('kitchen', 'Kitchen'),
                  SegmentedOption('garden', 'Garden'),
                  SegmentedOption('bathroom', 'Bathroom'),
                  SegmentedOption('cellar', 'Cellar'),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  ),
  const Spec(
    id: 'notes',
    title: 'Notes',
    note: 'A plain line: information, never an alarm. The same frame everywhere, with more or less room.',
    children: [
      Specimen(
        onPage: true,
        child: Column(
          spacing: 14,
          children: [
            Note('You are still signed in: signing out did not work. Try again.'),
            Note(
              'The picture of Cordless drill was not sent.',
              action: ArcadeButton(id: 'dismiss', label: 'Dismiss', size: ButtonSize.sm, onPressed: _nothing),
            ),
            Note('A name is needed.', look: NoteLook.field),
            Note(
              'We sent a link to sam@example.test. It is good for one day.',
              title: 'Check your inbox',
              look: NoteLook.aside,
            ),
            Note('There is already a Garage in Home.', look: NoteLook.line),
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink('Forgot your password?', id: 'sample', url: '/forgot-password', onPressed: _nothing),
            ),
          ],
        ),
      ),
    ],
  ),
  const Spec(
    id: 'loading',
    title: 'Loading',
    note: 'While a screen reads its data it says so in one plain line. Nothing turns or blinks.',
    children: [
      Specimen(
        onPage: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            LoadingLine('Reading your tasks…', id: 'sample'),
            SchedulePlain.waiting(label: 'In plain words', message: 'Working out the schedule…'),
          ],
        ),
      ),
    ],
  ),
  const Spec(
    id: 'qr-code',
    title: 'QR code',
    note: 'Dark on a light ground in every theme, with the light border that a scanner needs.',
    children: [
      Specimen(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(width: 160, child: _SheetCode()),
        ),
      ),
    ],
  ),
  Spec(
    id: 'more-rows',
    title: 'More rows',
    note: 'A task to try, with a time; one to read only; a member, an invite, an item and a place.',
    children: [
      Specimen(
        onPage: true,
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                const _LiveTask(),
                const TaskCard(
                  id: 'later',
                  title: 'Water the fiddle-leaf',
                  checkLabel: 'Done: Water the fiddle-leaf',
                  meta: 'Every 2 weeks',
                  plain: true,
                ),
                const ArcadeRow(
                  id: 'member.sam',
                  name: 'Sam',
                  leading: MemberMark('Sam', color: MemberColor.yellow),
                  tags: [
                    Tag('You', tint: TagTint.dim),
                    Tag('Owner', tint: TagTint.role),
                  ],
                ),
                ArcadeRow(
                  id: 'invite.noor',
                  name: 'Noor',
                  dashed: true,
                  leading: const MemberMark('Noor'),
                  tags: const [Tag('Invited')],
                  lines: const ['noor@example.test', 'Link good until Wed 9 Dec'],
                  keys: [
                    ArcadeButton(
                      id: 'invite.resend',
                      label: 'Send again',
                      variant: ButtonVariant.secondary,
                      size: ButtonSize.sm,
                      onPressed: () {},
                    ),
                    ArcadeButton(
                      id: 'invite.withdraw',
                      label: 'Withdraw',
                      size: ButtonSize.sm,
                      variant: ButtonVariant.discard,
                      onPressed: () {},
                    ),
                  ],
                ),
                ArcadeRow(
                  id: 'item.drill',
                  name: 'Cordless drill',
                  url: '/things/items/drill',
                  onOpen: () {},
                  lit: true,
                  lines: const ['Garage, Left cupboard'],
                ),
                ArcadeRow(
                  id: 'place.garage',
                  name: 'Garage',
                  url: '/things/garage',
                  onOpen: () {},
                  dense: true,
                  leading: HandleKey(id: 'garage', label: 'Move Garage', onMove: (_) {}),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  ),
  Spec(
    id: 'page-head',
    title: 'Page head and panel',
    note: 'The top of a screen, and a numbered part of one. On a phone only the task screens show the main key.',
    children: [
      Specimen(
        onPage: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHead(
              'Now',
              eyebrow: 'Wednesday 2 December',
              sub: 'What today asks for, and what is still open.',
              actionOnPhone: true,
              action: ArcadeButton(
                id: 'add-task',
                label: 'Add task',
                plus: true,
                variant: ButtonVariant.primary,
                size: ButtonSize.lg,
                onPressed: () {},
              ),
            ),
            Panel(
              id: 'panel-language',
              number: 3,
              title: 'Language',
              child: ArcadeText('The app speaks it at once.', style: context.type.bodyDim),
            ),
          ],
        ),
      ),
    ],
  ),
];

void _nothing() {}
void _drop(bool _) {}
void _dropText(String _) {}

class _TryBusy extends StatefulWidget {
  const _TryBusy();

  @override
  State<_TryBusy> createState() => _TryBusyState();
}

class _TryBusyState extends State<_TryBusy> {
  final _save = OnceGuard();

  @override
  void dispose() {
    _save.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _save,
    builder: (context, _) => ArcadeButton(
      id: 'try-busy',
      label: 'Save task',
      variant: ButtonVariant.primary,
      busy: _save.busy,
      onPressed: () => _save.run(() => Future<void>.delayed(const Duration(seconds: 2))).ignore(),
    ),
  );
}

class _Password extends StatefulWidget {
  const _Password();

  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> {
  final _text = TextEditingController(text: 'correct horse');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PasswordField(
    label: 'Password',
    words: (show: 'Show', hide: 'Hide', showName: 'Show password', hideName: 'Hide password'),
    controller: _text,
  );
}

/// A row to try: check or discard it, take it back, or let it go. It comes back after a moment.
class _LiveTask extends StatefulWidget {
  const _LiveTask();

  @override
  State<_LiveTask> createState() => _LiveTaskState();
}

class _LiveTaskState extends State<_LiveTask> {
  static const _away = Duration(milliseconds: 1500);

  TaskCardStatus _status = TaskCardStatus.open;
  bool _leaving = false;
  Timer? _next;

  void _set(TaskCardStatus status) {
    _next?.cancel();
    setState(() {
      _status = status;
      _leaving = false;
    });
    if (status == TaskCardStatus.open) return;
    _next = Timer(ArcadeMotion.undo, () => setState(() => _leaving = true));
  }

  void _comeBack() => _next = Timer(_away, () => _set(TaskCardStatus.open));

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final done = _status == TaskCardStatus.donePending;
    return TaskCard(
      id: 'live',
      title: 'Take the recycling out',
      checkLabel: 'Done: Take the recycling out',
      time: const TimePlate('8:30 AM', semanticLabel: 'At 8:30 AM'),
      meta: 'Every week',
      chips: const [
        ArcadeChip.person('Vera', color: MemberColor.violet),
        ArcadeChip.place('Kitchen'),
      ],
      status: _status,
      leaving: _leaving,
      onGone: _comeBack,
      onOpen: _nothing,
      onCheckedChange: (_) => _set(TaskCardStatus.donePending),
      discardLabel: 'Discard',
      discardSemanticLabel: 'Discard: Take the recycling out',
      onDiscard: () => _set(TaskCardStatus.discardedPending),
      undo: undoRow(
        'live',
        done ? 'Done' : 'Discarded',
        next: 'Next one on Wed 9 Dec.',
        onUndo: () => _set(TaskCardStatus.open),
      ),
    );
  }
}

class _SheetCode extends StatelessWidget {
  const _SheetCode();

  @override
  Widget build(BuildContext context) =>
      QrCodeView(QrSquares('https://example.org'), id: 'sheet', label: 'QR code of an address');
}
