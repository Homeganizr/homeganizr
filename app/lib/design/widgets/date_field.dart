import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';
import 'button.dart';
import 'dialog.dart';
import 'typed_field.dart';

/// The words and the order of a date in the person's language. `dateWords` in `shell/form_words.dart` makes them.
@immutable
class DateWords {
  const DateWords({
    required this.dayFirst,
    required this.placeholder,
    required this.choose,
    required this.previousMonth,
    required this.nextMonth,
    required this.today,
    required this.clear,
    required this.cancel,
    required this.weekdays,
    required this.monthYear,
    required this.longDay,
  });

  /// 05/12/2026 is the fifth of December. Otherwise it is the twelfth of May.
  final bool dayFirst;

  /// How to write a date: "dd/mm/yyyy".
  final String placeholder;

  /// The sign that opens the calendar, and the bar of the calendar.
  final String choose;
  final String previousMonth;
  final String nextMonth;
  final String today;
  final String clear;
  final String cancel;

  /// Seven short names, Monday first.
  final List<String> weekdays;

  /// "December 2026", for a day of that month.
  final String Function(String day) monthYear;

  /// "Saturday 5 December 2026", which a screen reader says for a day of the calendar.
  final String Function(String day) longDay;
}

/// A date that is typed, or picked in a calendar. The value is a calendar day as the server writes it, `2026-12-05`, and
/// null when the field is empty.
///
/// It takes a date with any separator, or with none, and `2026-12-05` too. Once the person leaves the field, the date
/// stands there as `05/12/2026`.
class ArcadeDateField extends StatelessWidget {
  const ArcadeDateField({
    super.key,
    required this.id,
    required this.label,
    required this.words,
    required this.value,
    required this.onChanged,
    this.onUnreadable,
    this.onSubmitted,
    this.clearable = false,
    this.today,
    this.hint,
    this.error,
    this.invalidBecause,
    this.hideLabel = false,
    this.enabled = true,
    this.busy = false,
    this.focusNode,
  });

  /// Its name for tests: `field.<id>`, and `button.<id>.pick` for the sign in it.
  final String id;
  final String label;
  final DateWords words;
  final String? value;

  /// Also called with null while what is typed is no date yet.
  final ValueChanged<String?> onChanged;

  /// True while something is typed that is no date. The value is null then, as for an empty field: a form that lets the
  /// date out needs this to refuse "31/02/2026".
  final ValueChanged<bool>? onUnreadable;
  final VoidCallback? onSubmitted;

  /// The calendar has a key that empties the field.
  final bool clearable;

  /// The household's day. The calendar marks it and has a key for it.
  final String? today;
  final String? hint;
  final String? error;
  final String? invalidBecause;

  /// The label is read but not drawn: the field stands in a line of bold words that say what it is. It is bold too, and
  /// only as wide as a date.
  final bool hideLabel;
  final bool enabled;
  final bool busy;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => TypedField(
    id: id,
    label: label,
    value: value,
    onChanged: onChanged,
    onUnreadable: onUnreadable,
    onSubmitted: onSubmitted,
    read: (text) => readDate(text, dayFirst: words.dayFirst),
    show: (day) => showDate(day, dayFirst: words.dayFirst),
    pick: () => _pick(context),
    pickLabel: words.choose,
    pickIcon: ArcadeIcons.upcoming,
    placeholder: words.placeholder,
    hint: hint,
    error: error,
    invalidBecause: invalidBecause,
    hideLabel: hideLabel,
    enabled: enabled,
    busy: busy,
    focusNode: focusNode,
    keyboardType: TextInputType.number,
    inputFormatters: const [_Slashes()],
    fits: hideLabel ? '30/12/2026' : null,
    minWidth: 172,
  );

  Future<String?> _pick(BuildContext context) => showArcadeDialog<String>(
    context,
    builder: (context) {
      void close([String? value]) => Navigator.of(context).pop(value);
      return ArcadeDialog(
        id: '$id.pick',
        barLabel: words.choose,
        title: label,
        actions: [
          ArcadeButton(id: '$id.cancel', label: words.cancel, onPressed: close),
          if (clearable && value != null) ArcadeButton(id: '$id.clear', label: words.clear, onPressed: () => close('')),
          if (today case final today?) ArcadeButton(id: '$id.today', label: words.today, onPressed: () => close(today)),
        ],
        children: [DateCalendar(id: id, words: words, value: value, today: today, onChosen: close)],
      );
    },
  );
}

/// The day of a typed date, or null.
String? readDate(String text, {required bool dayFirst}) {
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
  if (iso != null) return _day(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
  final typed =
      RegExp(r'^(\d{1,2})[/. -]+(\d{1,2})[/. -]+(\d{4})$').firstMatch(text) ??
      RegExp(r'^(\d{2})(\d{2})(\d{4})$').firstMatch(text);
  if (typed == null) return null;
  final first = int.parse(typed[1]!);
  final second = int.parse(typed[2]!);
  return _day(int.parse(typed[3]!), dayFirst ? second : first, dayFirst ? first : second);
}

/// `2026-12-05` as "05/12/2026", or "12/05/2026".
String showDate(String day, {required bool dayFirst}) {
  final [year, month, date] = day.split('-');
  return dayFirst ? '$date/$month/$year' : '$month/$date/$year';
}

/// Null for a day that does not exist, and for a year that is not finished (0202).
String? _day(int year, int month, int date) {
  final at = DateTime.utc(year, month, date);
  return year < 1000 || at.month != month || at.day != date ? null : _write(at);
}

String _write(DateTime at) => at.toIso8601String().substring(0, 10);

/// Puts the slashes in while the digits are typed, because a phone's number keys have none. It touches only what is
/// typed at the end.
class _Slashes extends TextInputFormatter {
  const _Slashes();

  static final _full = RegExp(r'^(\d\d|\d\d?/\d\d)$');
  static final _over = RegExp(r'^(\d\d|\d\d?/\d\d)(\d)$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    final text = now.text;
    final typedAtEnd =
        text.length == old.text.length + 1 &&
        text.startsWith(old.text) &&
        now.selection == TextSelection.collapsed(offset: text.length);
    if (!typedAtEnd) return now;
    // The person types the slash that is there already.
    if (text.endsWith('//')) return old;
    final String to;
    if (_full.hasMatch(text)) {
      to = '$text/';
    } else if (_over.firstMatch(text) case final match?) {
      to = '${match[1]}/${match[2]}';
    } else {
      return now;
    }
    return TextEditingValue(
      text: to,
      selection: TextSelection.collapsed(offset: to.length),
    );
  }
}

/// A month of days, one of which can be chosen. The arrows move by a day or a week, Home and End inside the week, Page Up
/// and Page Down by a month, and by a year with Shift. [ArcadeDateField] shows it in a dialog.
class DateCalendar extends StatefulWidget {
  const DateCalendar({
    super.key,
    required this.id,
    required this.words,
    required this.value,
    required this.onChosen,
    this.today,
  });

  /// Its name for tests: `day.<id>.2026-12-05` for a day, `button.<id>.previous` and `button.<id>.next`.
  final String id;
  final DateWords words;
  final String? value;
  final ValueChanged<String> onChosen;
  final String? today;

  @override
  State<DateCalendar> createState() => _DateCalendarState();
}

class _DateCalendarState extends State<DateCalendar> {
  static const _cells = 42;

  /// One for each place of the grid: a place stays when the month changes.
  final _nodes = List.generate(_cells, (_) => FocusNode());

  /// The day that has the focus, or gets it from the Tab key.
  late DateTime _at = switch (widget.value ?? widget.today) {
    final day? => DateTime.parse('${day}T00:00:00Z'),
    null => DateTime.utc(DateTime.now().year, DateTime.now().month, DateTime.now().day),
  };

  @override
  void initState() {
    super.initState();
    // Not `autofocus`: the dialog would give the focus to its first control before that.
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _nodes[_index].requestFocus() : null);
  }

  /// The Monday of the week that the month starts in.
  DateTime get _first {
    final first = DateTime.utc(_at.year, _at.month);
    return first.subtract(Duration(days: first.weekday - 1));
  }

  /// The place of [_at] in the grid.
  int get _index => _at.difference(_first).inDays;

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _goTo(DateTime day) {
    if (day.year < 1000 || day.year > 9999) return;
    setState(() => _at = day);
  }

  DateTime _monthsOn(int count) {
    final last = DateTime.utc(_at.year, _at.month + count + 1, 0);
    return DateTime.utc(last.year, last.month, _at.day > last.day ? last.day : _at.day);
  }

  KeyEventResult _onKey(KeyEvent event) {
    final months = HardwareKeyboard.instance.isShiftPressed ? 12 : 1;
    DateTime days(int count) => _at.add(Duration(days: count));
    final to = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => days(-1),
      LogicalKeyboardKey.arrowRight => days(1),
      LogicalKeyboardKey.arrowUp => days(-7),
      LogicalKeyboardKey.arrowDown => days(7),
      LogicalKeyboardKey.home => days(1 - _at.weekday),
      LogicalKeyboardKey.end => days(7 - _at.weekday),
      LogicalKeyboardKey.pageUp => _monthsOn(-months),
      LogicalKeyboardKey.pageDown => _monthsOn(months),
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) {
      _goTo(to);
      _nodes[_index].requestFocus();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final words = widget.words;
    final first = _first;
    Widget turn(String name, String label, ArcadeIcons icon, int months) => Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
      child: ArcadeButton(
        id: '${widget.id}.$name',
        label: label,
        icon: icon,
        square: true,
        size: ButtonSize.sm,
        tallTarget: true,
        onPressed: () => _goTo(_monthsOn(months)),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: ArcadeSpace.s2,
          children: [
            turn('previous', words.previousMonth, ArcadeIcons.previous, -1),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: ArcadeText(words.monthYear(_write(_at)), style: type.bodyStrong, textAlign: TextAlign.center),
              ),
            ),
            turn('next', words.nextMonth, ArcadeIcons.next, 1),
          ],
        ),
        // Each day says its weekday.
        ExcludeSemantics(
          child: Row(
            children: [
              for (final weekday in words.weekdays)
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ArcadeText(weekday, style: type.small),
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (var week = 0; week < _cells; week += 7)
          Row(
            spacing: 2,
            children: [
              for (var i = week; i < week + 7; i++) Expanded(child: _cell(context, i, first.add(Duration(days: i)))),
            ],
          ),
      ],
    );
  }

  Widget _cell(BuildContext context, int index, DateTime at) {
    final colors = context.colors;
    final day = _write(at);
    final chosen = day == widget.value;
    final isToday = day == widget.today;
    return Pressable(
      onPressed: () => widget.onChosen(day),
      focusNode: _nodes[index],
      skipTraversal: at != _at,
      onKey: _onKey,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'day.${widget.id}.$day',
        label: [widget.words.longDay(day), if (isToday) widget.words.today].join(', '),
        button: true,
        selected: chosen,
        enabled: true,
        onTap: onTap,
      ),
      builder: (context, state) => Face(
        look: FaceLook(
          face: chosen
              ? colors.surfaceWell
              : state.hovered || state.pressed
              ? colors.surfaceKey
              : colors.none,
          edge: chosen
              ? colors.stateLit
              : isToday
              ? colors.borderKey
              : colors.none,
        ),
        ringed: state.focused,
        minHeight: 38,
        child: Center(
          heightFactor: 1,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ArcadeText(
              '${at.day}',
              style: context.type.bodyStrong.copyWith(
                color: chosen
                    ? colors.stateLit
                    : at.month == _at.month
                    ? null
                    : colors.textFaint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
