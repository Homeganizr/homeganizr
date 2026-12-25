import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/bleed.dart';
import '../base/input_modality.dart';
import '../theme.dart';
import 'button.dart';
import 'select.dart';

/// The time zone in words ("Your days follow Paris") and, beside it, its key. [strong] is the part to show strongly.
class TimeZoneRow extends StatelessWidget {
  const TimeZoneRow(this.text, {super.key, this.strong, this.action});

  final String text;

  /// The end of the line, "Paris".
  final String? strong;

  /// A small key with [ArcadeButton.tallTarget]: "Change" or "Done". The row is no taller for it: what a finger can press
  /// reaches 5px above and below, into the gaps between the rows.
  final Widget? action;

  @override
  Widget build(BuildContext context) => Bleed(
    by: EdgeInsets.symmetric(vertical: action == null ? 0 : 5),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: [
        ArcadeText.rich(
          TextSpan(
            children: [
              TextSpan(text: text),
              if (strong case final strong?)
                TextSpan(
                  text: ' $strong',
                  style: TextStyle(color: context.colors.textStrong, fontWeight: FontWeight.w700),
                ),
            ],
          ),
          style: context.type.small,
        ),
        ?action,
      ],
    ),
  );
}

/// The choice of a time zone: a label over a select of full zone names, and the keys under it.
class TimeZonePicker extends StatefulWidget {
  const TimeZonePicker({
    super.key,
    this.id = 'time-zone',
    required this.label,
    required this.zones,
    required this.value,
    required this.onChanged,
    required this.searchLabel,
    required this.noMatch,
    required this.matches,
    this.alternate,
    this.busy = false,
    this.focusNode,
    this.invalidBecause,
    this.children = const [],
  });

  /// The select's name for tests: `select.<id>`.
  final String id;
  final String label;
  final List<String> zones;
  final String value;
  final ValueChanged<String>? onChanged;

  /// The search at the top of the list: see [SelectSearch]. [matches] says whether a zone's name holds what was typed.
  final String searchLabel;
  final String noMatch;
  final bool Function(String name, String typed) matches;

  /// The name that the device reported when the server does not know it, offered so that the person can choose it.
  final SelectOption? alternate;
  final bool busy;

  /// For a screen that moves the focus to the choice when the picker opens.
  final FocusNode? focusNode;

  /// See [ArcadeSelect.invalidBecause].
  final String? invalidBecause;

  /// Keys under the choice, when the picker saves by itself.
  final List<Widget> children;

  @override
  State<TimeZonePicker> createState() => _TimeZonePickerState();
}

class _TimeZonePickerState extends State<TimeZonePicker> {
  @override
  void initState() {
    super.initState();
    // It opens in the place of the key that was pressed and takes its focus: the ring shows where that went, after a
    // click too, as in a browser.
    if (widget.focusNode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => InputModality.instance.keyboard.value = true);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      ExcludeSemantics(child: ArcadeText(widget.label, style: context.type.fieldLabel)),
      ArcadeSelect(
        id: widget.id,
        label: widget.label,
        block: true,
        busy: widget.busy,
        focusNode: widget.focusNode,
        invalidBecause: widget.invalidBecause,
        options: [?widget.alternate, for (final zone in widget.zones) SelectOption(zone)],
        value: widget.value,
        onChanged: widget.onChanged,
        search: SelectSearch(
          label: widget.searchLabel,
          noMatch: widget.noMatch,
          matches: (option, typed) => widget.matches(option.label, typed),
        ),
      ),
      ...widget.children,
    ],
  );
}
