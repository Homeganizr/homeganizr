import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../icons.dart';
import '../theme.dart';
import 'text_input.dart';
import 'well_sign.dart';

/// What the date field and the time field share: a value that is typed in the person's way of writing, or picked in a
/// dialog that the sign inside the field opens.
class TypedField extends StatefulWidget {
  const TypedField({
    super.key,
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.read,
    required this.show,
    required this.pick,
    required this.pickLabel,
    required this.pickIcon,
    required this.placeholder,
    this.onUnreadable,
    this.onSubmitted,
    this.hint,
    this.error,
    this.invalidBecause,
    this.hideLabel = false,
    this.enabled = true,
    this.busy = false,
    this.focusNode,
    this.keyboardType,
    this.inputFormatters,
    this.fits,
    this.minWidth = 0,
  });

  final String id;
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final ValueChanged<bool>? onUnreadable;
  final VoidCallback? onSubmitted;

  /// The value of a text, or null when it has none.
  final String? Function(String text) read;

  /// How a value is written in the field.
  final String Function(String value) show;

  /// Opens the dialog. It answers the value, an empty text to clear the field, or null to change nothing.
  final Future<String?> Function() pick;
  final String pickLabel;
  final ArcadeIcons pickIcon;
  final String placeholder;
  final String? hint;
  final String? error;
  final String? invalidBecause;
  final bool hideLabel;
  final bool enabled;
  final bool busy;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  /// A value that has room, when the field is bold and as wide as its value. Null: it fills its place.
  final String? fits;
  final double minWidth;

  @override
  State<TypedField> createState() => _TypedFieldState();
}

class _TypedFieldState extends State<TypedField> {
  late final _text = TextEditingController(text: _shown(widget.value));
  final _ownNode = FocusNode();
  FocusNode get _node => widget.focusNode ?? _ownNode;

  /// The value that the form was last told.
  late String? _told = widget.value;
  bool _unreadable = false;

  String _shown(String? value) => value == null ? '' : widget.show(value);

  @override
  void didUpdateWidget(TypedField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _told) {
      _told = widget.value;
      _write(_shown(widget.value));
      if (_unreadable) {
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _setUnreadable(false) : null);
      }
    } else if (!_node.hasFocus && _told != null) {
      // The language or the time format may have changed.
      _write(_shown(_told));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _ownNode.dispose();
    super.dispose();
  }

  void _write(String text) {
    if (_text.text != text) _text.text = text;
  }

  void _setUnreadable(bool unreadable) {
    if (unreadable == _unreadable) return;
    _unreadable = unreadable;
    widget.onUnreadable?.call(unreadable);
  }

  void _tell(String? value) {
    if (value == _told) return;
    _told = value;
    widget.onChanged(value);
  }

  void _onTyped(String text) {
    final value = widget.read(text.trim());
    _setUnreadable(value == null && text.trim().isNotEmpty);
    _tell(value);
  }

  /// Once the person is done, the value stands there as the app writes it. A text without a value stays to be corrected.
  void _tidy() {
    if (widget.read(_text.text.trim()) case final value?) _write(_shown(value));
  }

  Future<void> _pick() async {
    final picked = await widget.pick();
    if (picked == null || !mounted || widget.busy || !widget.enabled) return;
    final value = picked.isEmpty ? null : picked;
    _write(_shown(value));
    _setUnreadable(false);
    _tell(value);
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) => focused ? null : _tidy(),
    child: ArcadeTextInput(
      id: widget.id,
      label: widget.label,
      controller: _text,
      focusNode: _node,
      onChanged: _onTyped,
      onSubmitted: (_) {
        _tidy();
        widget.onSubmitted?.call();
      },
      hint: widget.hint,
      placeholder: widget.placeholder,
      spokenHint: widget.placeholder,
      error: widget.error,
      invalidBecause: widget.invalidBecause,
      hideLabel: widget.hideLabel,
      enabled: widget.enabled,
      busy: widget.busy,
      keyboardType: widget.keyboardType,
      inputFormatters: widget.inputFormatters,
      autocorrect: false,
      look: widget.fits == null ? TextInputLook.plain : TextInputLook.bold,
      wellWidth: switch (widget.fits) {
        // Both edges, the room before the text, the sign and the caret.
        final fits? => math.max(
          widget.minWidth,
          naturalWidth(context, fits, context.type.bodyStrong) + 4 + 12 + 46 + 2,
        ),
        null => null,
      },
      sign: WellSign(
        id: '${widget.id}.pick',
        label: '${widget.pickLabel}: ${widget.label}',
        icon: widget.pickIcon,
        busy: widget.busy,
        onPressed: widget.enabled ? _pick : null,
      ),
    ),
  );
}
