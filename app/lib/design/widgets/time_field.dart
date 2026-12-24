import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../icons.dart';
import '../theme.dart';
import 'button.dart';
import 'dialog.dart';
import 'select.dart';
import 'typed_field.dart';

/// The words of a time, in the person's language and time format. `timeWords` in `shell/form_words.dart` makes them.
@immutable
class TimeWords {
  const TimeWords({
    required this.is12Hour,
    required this.placeholder,
    required this.choose,
    required this.hour,
    required this.minute,
    required this.set,
    required this.clear,
    required this.cancel,
    required this.show,
  });

  final bool is12Hour;

  /// How to write a time: "hh:mm".
  final String placeholder;

  /// The sign that opens the dialog, and the bar of the dialog.
  final String choose;
  final String hour;
  final String minute;

  /// The key that takes the time of the dialog.
  final String set;
  final String clear;
  final String cancel;

  /// "8:00 PM" or "20:00", for `20:00`.
  final String Function(String time) show;
}

/// A time of day that is typed, or picked in a dialog. The value is `20:00`, and null when the field is empty.
///
/// It takes "20:30", "2030", "20h30", "8", and "8:30 PM" or "8pm". Once the person leaves the field, the time stands
/// there in their format.
class ArcadeTimeField extends StatelessWidget {
  const ArcadeTimeField({
    super.key,
    required this.id,
    required this.label,
    required this.words,
    required this.value,
    required this.onChanged,
    this.onUnreadable,
    this.onSubmitted,
    this.clearable = false,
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
  final TimeWords words;
  final String? value;

  /// Also called with null while what is typed is no time yet.
  final ValueChanged<String?> onChanged;

  /// True while something is typed that is no time. The value is null then, as for an empty field.
  final ValueChanged<bool>? onUnreadable;
  final VoidCallback? onSubmitted;

  /// The dialog has a key that empties the field.
  final bool clearable;
  final String? hint;
  final String? error;
  final String? invalidBecause;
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
    read: readTime,
    show: _show,
    pick: () => _pick(context),
    pickLabel: words.choose,
    pickIcon: ArcadeIcons.time,
    placeholder: words.placeholder,
    hint: hint,
    error: error,
    invalidBecause: invalidBecause,
    hideLabel: hideLabel,
    enabled: enabled,
    busy: busy,
    focusNode: focusNode,
    // Number keys have no letters for AM and PM.
    keyboardType: words.is12Hour ? TextInputType.datetime : TextInputType.number,
    fits: _show('20:30'),
    minWidth: 151,
  );

  /// The hour has two digits in the field, as in a browser's.
  String _show(String time) {
    final shown = words.show(time);
    return RegExp(r'^\d\D').hasMatch(shown) ? '0$shown' : shown;
  }

  Future<String?> _pick(BuildContext context) {
    var [hour, minute] = (value ?? '12:00').split(':');
    String two(int number) => '$number'.padLeft(2, '0');
    // "8 PM" from "8:00 PM", so that the hour alone says which half of the day it is.
    String hourWords(String hour) => words.is12Hour ? words.show('$hour:00').replaceFirst(':00', '') : hour;
    return showArcadeDialog<String>(
      context,
      builder: (context) {
        void close([String? value]) => Navigator.of(context).pop(value);
        return StatefulBuilder(
          builder: (context, setState) => ArcadeDialog(
            id: '$id.pick',
            barLabel: words.choose,
            title: label,
            actions: [
              ArcadeButton(id: '$id.cancel', label: words.cancel, onPressed: close),
              if (clearable && value != null)
                ArcadeButton(id: '$id.clear', label: words.clear, onPressed: () => close('')),
              ArcadeButton(
                id: '$id.set',
                label: words.set,
                variant: ButtonVariant.primary,
                onPressed: () => close('$hour:$minute'),
              ),
            ],
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _part(
                    context,
                    words.hour,
                    ArcadeSelect(
                      id: '$id.hour',
                      label: words.hour,
                      value: hour,
                      options: [for (var i = 0; i < 24; i++) SelectOption(two(i), hourWords(two(i)))],
                      onChanged: (value) => setState(() => hour = value),
                    ),
                  ),
                  _part(
                    context,
                    words.minute,
                    ArcadeSelect(
                      id: '$id.minute',
                      label: words.minute,
                      value: minute,
                      options: [for (var i = 0; i < 60; i++) SelectOption(two(i))],
                      onChanged: (value) => setState(() => minute = value),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _part(BuildContext context, String name, Widget select) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      ExcludeSemantics(child: ArcadeText(name, style: context.type.fieldLabel)),
      select,
    ],
  );
}

/// The time of a typed text as `20:00`, or null.
String? readTime(String text) {
  final typed = RegExp(r'^(\d{1,2})(?:[:.h]?(\d{2}))?h?(?:([ap])\.?m?\.?)?$')
      .firstMatch(text.toLowerCase().replaceAll(RegExp(r'\s'), ''));
  if (typed == null) return null;
  var hour = int.parse(typed[1]!);
  final minute = int.parse(typed[2] ?? '0');
  if (typed[3] case final half?) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (half == 'p' ? 12 : 0);
  }
  return hour > 23 || minute > 59 ? null : '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';
}
