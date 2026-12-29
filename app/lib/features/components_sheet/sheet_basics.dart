import 'package:flutter/widgets.dart';

import '../../design/design.dart';
import 'sheet_dates.dart';
import 'sheet_parts.dart';

const rest = 'Rest';
const hover = 'Hover';
const pressed = 'Pressed';
const selected = 'Selected';
const focus = 'Focus';
const disabled = 'Disabled';

/// The states that most controls have: name, forced look, disabled.
const states = <(String, PreviewState?, bool)>[
  (rest, null, false),
  (hover, PreviewState.hover, false),
  (pressed, PreviewState.pressed, false),
  (focus, PreviewState.focus, false),
  (disabled, null, true),
];

/// The same, with the chosen one: name, forced look, chosen, disabled.
const chosenStates = <(String, PreviewState?, bool, bool)>[
  (rest, null, false, false),
  (hover, PreviewState.hover, false, false),
  (pressed, PreviewState.pressed, false, false),
  (selected, null, true, false),
  (focus, PreviewState.focus, false, false),
  (disabled, null, false, true),
];

/// Colour, type and the controls. [width] is the width of a part.
List<Spec> basicSpecs(BuildContext context, double width) => [
  Spec(
    id: 'colour',
    title: 'Colour',
    note:
        'Indigo surfaces carry everything. Magenta is the one main action, cyan is state (selected, done, current), '
        "yellow is kept for focus and small labels. People carry a marker colour; cyan is never a person's colour. "
        'Shown here are the semantic variables and what they resolve to.',
    children: [
      const Sub('Surfaces and lines', first: true),
      Swatches(const [
        'surface-well',
        'surface-page',
        'surface-card',
        'surface-key',
        'border-line',
        'border-key',
      ], width: width),
      const Sub('Action, state and accents'),
      Swatches(const [
        'action-face',
        'action-slab',
        'state-lit',
        'state-slab',
        'state-soft',
        'label-accent',
        'label-accent-slab',
      ], width: width),
      const Sub('Member markers · people only, never state'),
      Swatches(const ['member-magenta', 'member-yellow', 'member-lime', 'member-violet', 'member-sky'], width: width),
      const Sub('Text'),
      Swatches(const ['text-strong', 'text-dim', 'text-faint', 'text-off'], width: width),
    ],
  ),
  Spec(
    id: 'type',
    title: 'Type',
    note:
        'Bungee for headings and key labels, Atkinson Hyperlegible for everything you read, Silkscreen for small '
        'cabinet labels.',
    children: [
      const TypeRow('Mega · Bungee 44–72', child: Heading('Now', look: HeadingLook.mega, level: 0)),
      const TypeRow('H1 · Bungee 28–40', child: Heading('Task editor', look: HeadingLook.h1, level: 0)),
      const TypeRow(
        'H2 · Bungee 20',
        child: Heading('Still open', look: HeadingLook.h2, level: 0, tint: Tint.cyan),
      ),
      const TypeRow('H3 · Bungee 16', child: Heading('If the day passes', look: HeadingLook.h3, level: 0)),
      TypeRow('Task title · Atkinson 17 bold', child: ArcadeText('Water the fiddle-leaf', style: context.type.rowName)),
      TypeRow(
        'Body · Atkinson 16',
        child: ArcadeText(
          'The first Wednesday of the month, every 3 months. Old paint cans go to the depot, not the curb.',
          style: context.type.body,
        ),
      ),
      TypeRow('Small · Atkinson 14', child: ArcadeText("Every month after it's done", style: context.type.small)),
      const TypeRow('Label · Silkscreen 12', child: SmallLabel('Wednesday 2 December 2026 · From earlier days')),
    ],
  ),
  Spec(
    id: 'buttons',
    title: 'Buttons',
    note:
        'Raised on a hard slab at rest. Pressing slides the face down onto the page and the slab disappears; release '
        'pops it back. Disabled sits flush and unlit. Press the “rest” ones.',
    children: [
      for (final (title, variant, label) in const [
        ('Primary', ButtonVariant.primary, 'Save task'),
        ('Secondary', ButtonVariant.secondary, 'Edit task'),
        ('Quiet', ButtonVariant.quiet, 'Cancel'),
        ('Discard · never red, never loud', ButtonVariant.discard, 'Discard'),
      ]) ...[
        Sub(title, first: variant == ButtonVariant.primary),
        Specimen(
          onPage: true,
          child: States(
            children: [
              for (final (state, preview, off) in states)
                (
                  state,
                  ArcadeButton(
                    id: '${variant.name}.${state.toLowerCase()}',
                    label: label,
                    variant: variant,
                    preview: preview,
                    onPressed: off ? null : () {},
                  ),
                ),
            ],
          ),
        ),
      ],
      const Sub('Sizes'),
      Specimen(
        onPage: true,
        child: Wrap(
          spacing: 14,
          runSpacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ArcadeButton(
              id: 'size.lg',
              label: 'Add task',
              plus: true,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              onPressed: () {},
            ),
            ArcadeButton(id: 'size.md', label: 'Default', variant: ButtonVariant.secondary, onPressed: () {}),
            ArcadeButton(id: 'size.sm', label: 'Small', size: ButtonSize.sm, onPressed: () {}),
            for (final (id, sign, label) in const [('fewer', '−', 'One less'), ('more', '+', 'One more')])
              ArcadeButton(
                id: 'size.$id',
                label: sign,
                semanticLabel: label,
                square: true,
                size: ButtonSize.sm,
                onPressed: () {},
              ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'check',
    title: 'Complete control',
    note: 'A raised square key. Done means it stays pressed in and lights up cyan.',
    children: [
      Specimen(
        child: States(
          children: [
            for (final (state, preview, on, off) in const [
              (rest, null, false, false),
              (hover, PreviewState.hover, false, false),
              (pressed, PreviewState.pressed, false, false),
              ('Done', null, true, false),
              (focus, PreviewState.focus, false, false),
              (disabled, null, false, true),
            ])
              (
                state,
                Bleed(
                  by: const EdgeInsets.all(ArcadeCheckbox.inset),
                  child: Held<bool>(
                    initial: on,
                    builder: (value, set) => ArcadeCheckbox(
                      id: 'sample.${state.toLowerCase()}',
                      label: 'Example, $state',
                      checked: value,
                      preview: preview,
                      onChanged: off ? null : set,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'toggle',
    title: 'Toggle',
    note: 'A raised block riding in a sunk track. On: it slides right and the track lights magenta.',
    children: [
      Specimen(
        child: States(
          cell: 230,
          children: [
            for (final (state, preview, on, off) in const [
              ('Off', null, false, false),
              ('On', null, true, false),
              (pressed, PreviewState.pressed, false, false),
              (focus, PreviewState.focus, false, false),
              (disabled, null, false, true),
            ])
              (
                state,
                Held<bool>(
                  initial: on,
                  builder: (value, set) => ArcadeToggle(
                    id: 'sample.${state.toLowerCase()}',
                    label: 'Ends on a date',
                    value: value,
                    preview: preview,
                    onChanged: off ? null : set,
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'seg',
    title: 'Segmented control',
    note:
        'A row of separate keys. The chosen one is latched down and lit; the others stand proud. Filter keys are the '
        'small kind, in a row that scrolls sideways on the phone.',
    children: [
      Specimen(
        child: TwoColumns(
          children: [
            Held<String>(
              initial: 'all',
              builder: (value, set) => SegmentedControl(
                id: 'who',
                legend: 'Default',
                value: value,
                onChanged: set,
                options: const [
                  SegmentedOption('all', 'Everyone'),
                  SegmentedOption('mine', 'Mine'),
                  SegmentedOption('sam', 'Sam'),
                ],
              ),
            ),
            Held<Set<String>>(
              initial: const {'mo', 'th'},
              builder: (value, set) => SegmentedControl.multiple(
                id: 'days',
                legend: 'Weekdays (multi-select)',
                look: SegmentedLook.days,
                values: value,
                onValuesChanged: set,
                options: const [
                  SegmentedOption('mo', 'Mo', semanticLabel: 'Monday'),
                  SegmentedOption('tu', 'Tu', semanticLabel: 'Tuesday'),
                  SegmentedOption('we', 'We', semanticLabel: 'Wednesday'),
                  SegmentedOption('th', 'Th', semanticLabel: 'Thursday'),
                  SegmentedOption('fr', 'Fr', semanticLabel: 'Friday'),
                ],
              ),
            ),
            Held<String>(
              initial: 'garage',
              builder: (value, set) => SegmentedControl(
                id: 'room',
                legend: 'Filter keys',
                small: true,
                scroll: true,
                value: value,
                onChanged: set,
                options: const [
                  SegmentedOption('any', 'Any room'),
                  SegmentedOption('garage', 'Garage'),
                  SegmentedOption('attic', 'Attic'),
                ],
              ),
            ),
          ],
        ),
      ),
      Specimen(
        after: true,
        child: States(
          children: [
            for (final (state, preview, on, off) in chosenStates)
              (
                state,
                SegmentedControl(
                  id: 'state-${state.toLowerCase()}',
                  legend: 'Example, $state',
                  hideLegend: true,
                  value: on ? 'garage' : null,
                  onChanged: (_) {},
                  options: [SegmentedOption('garage', 'Garage', preview: preview, disabled: off)],
                ),
              ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'cards',
    title: 'Option cards',
    note:
        'Cards to choose one thing from, each with a lamp, a title and a line saying what it means. The chosen card is '
        'latched down and lit; the others stand proud. Arrow keys move the choice.',
    children: [
      Specimen(
        child: Held<String>(
          initial: 'one',
          builder: (value, set) => OptionCards(
            id: 'kind',
            legend: 'Kind of task',
            value: value,
            onChanged: set,
            options: const [
              OptionCard('one', title: 'One-off', text: _oneText),
              OptionCard(
                'two',
                title: 'Repeats after completion',
                text: 'The clock restarts on the day it actually gets done.',
              ),
            ],
          ),
        ),
      ),
      Specimen(
        after: true,
        child: States(
          cell: 230,
          children: [
            for (final (state, preview, on, off) in chosenStates)
              (
                state,
                IntrinsicWidth(
                  child: OptionCards(
                    id: 'card-${state.toLowerCase()}',
                    legend: 'Example, $state',
                    value: on ? 'one' : null,
                    busy: off,
                    onChanged: (_) {},
                    options: [OptionCard('one', title: 'One-off', text: _oneText, preview: preview)],
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'fields',
    title: 'Input and select',
    note:
        'You type into a well, so text inputs are sunk into the page. You press a select, so it is raised like a key.',
    children: [
      const Specimen(
        child: TwoColumns(
          children: [
            ArcadeTextInput(id: 'title', label: 'Title', initialValue: 'Clean gutters'),
            ArcadeTextInput(id: 'title-empty', label: 'Title · empty', placeholder: 'What needs doing?'),
            ArcadeTextInput(
              id: 'focus',
              label: 'Focus',
              initialValue: 'Test smoke detectors',
              preview: PreviewState.focus,
            ),
            ArcadeTextInput(id: 'disabled', label: 'Disabled', initialValue: 'Change AC filter', enabled: false),
            ArcadeTextInput(
              id: 'notes',
              label: 'Notes',
              multiline: true,
              initialValue: 'Filters are on the shelf above the dryer.',
              hint: 'Optional. Shown when the task is opened.',
            ),
            ArcadeTextInput(
              id: 'interval',
              label: 'Interval',
              look: TextInputLook.number,
              keyboardType: TextInputType.number,
              initialValue: '3',
            ),
          ],
        ),
      ),
      Specimen(
        after: true,
        child: States(
          children: [
            for (final (state, preview, off) in states)
              (
                state,
                Held<String>(
                  initial: 'Garage',
                  builder: (value, set) => ArcadeSelect(
                    id: 'room-${state.toLowerCase()}',
                    label: 'Room, $state',
                    value: value,
                    preview: preview,
                    onChanged: off ? null : set,
                    options: const [
                      SelectOption('Garage'),
                      SelectOption('Kitchen'),
                      SelectOption('Attic'),
                      SelectOption('Garden'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  ),
  Spec(
    id: 'chips',
    title: 'Chips',
    note:
        'Chips are information, not controls, so they lie flat. People carry a coloured initial block; rooms carry a '
        'cyan outline.',
    children: [
      const Specimen(
        child: Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            ArcadeChip.person('Julien'),
            ArcadeChip.person('Sam', color: MemberColor.yellow),
            ArcadeChip.person('Noor', color: MemberColor.lime),
            ArcadeChip.person('Vera', color: MemberColor.violet),
            ArcadeChip.person('Ines', color: MemberColor.sky),
            ArcadeChip.place('Kitchen'),
            ArcadeChip.place('Garage'),
            ArcadeChip.place('Attic'),
            ArcadeChip.more(2, names: 'Cellar, Garden'),
            ArcadeChip.count('2/5', said: 'Steps ticked: 2 of 5'),
            ArcadeChip.none('Nobody'),
            ArcadeChip.none('No place'),
          ],
        ),
      ),
      const Sub('Member key · leads to Me'),
      Specimen(
        onPage: true,
        child: States(
          children: [
            for (final (state, preview, current) in const [
              (rest, null, false),
              (hover, PreviewState.hover, false),
              (pressed, PreviewState.pressed, false),
              (selected, null, true),
              (focus, PreviewState.focus, false),
            ])
              (
                state,
                MemberKey(
                  'Sam',
                  id: 'member-key.${state.toLowerCase()}',
                  color: MemberColor.yellow,
                  label: 'Me, Sam',
                  url: '/me',
                  current: current,
                  preview: preview,
                  onPressed: () {},
                ),
              ),
          ],
        ),
      ),
    ],
  ),
];

const _oneText = 'Happens once, on a day, by a deadline, or whenever.';

/// Keeps the value of a sample, so that it can be tried.
class Held<T> extends StatefulWidget {
  const Held({super.key, required this.initial, required this.builder});

  final T initial;
  final Widget Function(T value, ValueChanged<T> set) builder;

  @override
  State<Held<T>> createState() => _HeldState<T>();
}

class _HeldState<T> extends State<Held<T>> {
  late T _value = widget.initial;

  @override
  Widget build(BuildContext context) => widget.builder(_value, (value) => setState(() => _value = value));
}

/// The part "Schedule sentence", with one sample for each kind of schedule.
Spec scheduleSpec(BuildContext context) => Spec(
  id: 'schedule',
  title: 'Schedule sentence',
  note:
      'The server restates a schedule in plain words, with its secondary note and next dates, in the chosen language. '
      'The task editor will show it under the schedule fields. Each sample below is asked of the server as it is.',
  children: [
    Specimen(
      onPage: true,
      child: SampleGrid(
        columns: context.windowWidth >= 700 ? 2 : 1,
        gap: 18,
        rowGap: 22,
        children: [
          for (final (name, sample) in scheduleSamples(DateTime.now()))
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Sub(name), sample]),
        ],
      ),
    ),
  ],
);
