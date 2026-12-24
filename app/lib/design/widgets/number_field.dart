import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../theme.dart';
import 'text_input.dart';

/// A short field for a whole number, bold and centred, with its unit beside it when it has one.
///
/// It hands out what was typed, also "", "1.5" and "5000". Nothing is corrected: read it with [wholeNumber], and say in
/// [error] or in a note why it is refused. The up and down arrows count, between [min] and [max].
class ArcadeNumberField extends StatefulWidget {
  const ArcadeNumberField({
    super.key,
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onSubmitted,
    this.min = 0,
    this.max,
    this.unitText,
    this.unit,
    this.hint,
    this.error,
    this.invalidBecause,
    this.hideLabel = false,
    this.enabled = true,
    this.busy = false,
    this.focusNode,
  }) : assert(unitText == null || unit == null, 'A unit is words or a widget.');

  /// Its name for tests: `field.<id>`.
  final String id;
  final String label;

  /// The text in the field.
  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;
  final int min;
  final int? max;

  /// What is counted, in words that a screen reader also reads: "days".
  final String? unitText;

  /// What is counted, as a control: an `ArcadeSelect` with days, weeks and months.
  final Widget? unit;
  final String? hint;
  final String? error;
  final String? invalidBecause;
  final bool hideLabel;
  final bool enabled;
  final bool busy;
  final FocusNode? focusNode;

  @override
  State<ArcadeNumberField> createState() => _ArcadeNumberFieldState();
}

class _ArcadeNumberFieldState extends State<ArcadeNumberField> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(ArcadeNumberField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _text.text) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => 1,
      LogicalKeyboardKey.arrowDown => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    if (event is KeyUpEvent || widget.busy || !widget.enabled) return KeyEventResult.handled;
    final now = wholeNumber(_text.text);
    // A text that is no number stays as it is, to be corrected.
    if (now == null && _text.text.trim().isNotEmpty) return KeyEventResult.handled;
    var to = now == null ? widget.min : now + step;
    if (widget.max case final max? when to > max) to = max;
    if (to < widget.min) to = widget.min;
    final text = '$to';
    if (text != _text.text) {
      _text.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      widget.onChanged(text);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: _onKey,
    child: ArcadeTextInput(
      id: widget.id,
      label: widget.label,
      look: TextInputLook.number,
      controller: _text,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
      keyboardType: TextInputType.number,
      autocorrect: false,
      beside: widget.unitText == null ? widget.unit : ArcadeText(widget.unitText!, style: context.type.bodyStrong),
      hint: widget.hint,
      error: widget.error,
      invalidBecause: widget.invalidBecause,
      hideLabel: widget.hideLabel,
      enabled: widget.enabled,
      busy: widget.busy,
      focusNode: widget.focusNode,
    ),
  );
}

/// The whole number of a typed text, or null when it is empty, no whole number, or outside [min] and [max].
int? wholeNumber(String text, {int min = 0, int? max}) {
  final digits = text.trim();
  if (!RegExp(r'^\d{1,9}$').hasMatch(digits)) return null;
  final number = int.parse(digits);
  return number < min || (max != null && number > max) ? null : number;
}
