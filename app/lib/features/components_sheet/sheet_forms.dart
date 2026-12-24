import '../../design/design.dart';
import 'sheet_basics.dart';
import 'sheet_parts.dart';

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

String _monthYear(String day) => '${_months[int.parse(day.substring(5, 7)) - 1]} ${day.substring(0, 4)}';

final _date = DateWords(
  dayFirst: true,
  placeholder: 'dd/mm/yyyy',
  choose: 'Choose a date',
  previousMonth: 'Previous month',
  nextMonth: 'Next month',
  today: 'Today',
  clear: 'Clear',
  cancel: 'Cancel',
  weekdays: [for (final day in _weekdays) day.substring(0, 2)],
  monthYear: _monthYear,
  longDay: (day) => '${_weekdays[DateTime.parse(day).weekday - 1]} ${int.parse(day.substring(8))} ${_monthYear(day)}',
);

final _time = TimeWords(
  is12Hour: true,
  placeholder: 'hh:mm AM',
  choose: 'Choose a time',
  hour: 'Hour',
  minute: 'Minute',
  set: 'Set',
  clear: 'Clear',
  cancel: 'Cancel',
  show: (time) {
    final hour = int.parse(time.substring(0, 2));
    return '${(hour + 11) % 12 + 1}${time.substring(2)} ${hour < 12 ? 'AM' : 'PM'}';
  },
);

void _drop(Object? value) {}
void _nothing() {}

/// The fields for a number, a date and a time, and the keys of a form.
Spec formSpec() => Spec(
  id: 'form-fields',
  title: 'Form fields',
  note:
      'A number, a date and a time. A date and a time can be typed, or picked with the key beside them. The keys of a '
      'form are pinned to the foot of a phone, and stand in the page on a computer.',
  children: [
    Specimen(
      child: TwoColumns(
        children: [
          Held<String>(
            initial: '3',
            builder: (value, set) => ArcadeNumberField(id: 'quantity', label: 'Quantity', value: value, onChanged: set),
          ),
          Held<(String, String)>(
            initial: ('2', 'weeks'),
            builder: (value, set) => ArcadeNumberField(
              id: 'every',
              label: 'Every',
              min: 1,
              max: 999,
              value: value.$1,
              onChanged: (every) => set((every, value.$2)),
              unit: ArcadeSelect(
                id: 'every-unit',
                label: 'Unit',
                value: value.$2,
                onChanged: (unit) => set((value.$1, unit)),
                options: const [SelectOption('days'), SelectOption('weeks'), SelectOption('months')],
              ),
            ),
          ),
          const ArcadeNumberField(
            id: 'number-error',
            label: 'Number · error',
            value: '1000',
            unitText: 'days',
            error: 'A whole number from 1 to 999.',
            onChanged: _drop,
          ),
          const ArcadeNumberField(
            id: 'number-disabled',
            label: 'Number · disabled',
            value: '3',
            enabled: false,
            onChanged: _drop,
          ),
          Held<String?>(
            initial: '2026-12-05',
            builder: (value, set) => ArcadeDateField(
              id: 'due',
              label: 'Date',
              words: _date,
              today: '2026-12-02',
              clearable: true,
              value: value,
              onChanged: set,
            ),
          ),
          Held<String?>(
            initial: null,
            builder: (value, set) =>
                ArcadeDateField(id: 'date-empty', label: 'Date · empty', words: _date, value: value, onChanged: set),
          ),
          ArcadeDateField(
            id: 'date-error',
            label: 'Date · error',
            words: _date,
            value: null,
            error: 'Choose a day.',
            onChanged: _drop,
          ),
          ArcadeDateField(
            id: 'date-busy',
            label: 'Date · busy',
            words: _date,
            value: '2026-12-05',
            busy: true,
            onChanged: _drop,
          ),
          Held<String?>(
            initial: '20:30',
            builder: (value, set) =>
                ArcadeTimeField(id: 'time', label: 'Time', words: _time, clearable: true, value: value, onChanged: set),
          ),
          ArcadeTimeField(
            id: 'time-disabled',
            label: 'Time · disabled',
            words: _time,
            value: '08:00',
            enabled: false,
            onChanged: _drop,
          ),
        ],
      ),
    ),
    const Specimen(
      after: true,
      maxWidth: 420,
      child: FormKeys(
        main: ArcadeButton(
          id: 'form.save',
          label: 'Save',
          variant: ButtonVariant.primary,
          size: ButtonSize.lg,
          onPressed: _nothing,
        ),
        others: [ArcadeButton(id: 'form.cancel', label: 'Cancel', size: ButtonSize.lg, onPressed: _nothing)],
      ),
    ),
  ],
);
