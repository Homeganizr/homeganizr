import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../base/arcade_text.dart';
import '../base/browser_field.dart';
import '../base/browser_text.dart';
import '../base/face.dart';
import '../base/page_text.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';
import 'note.dart';

enum TextInputLook {
  plain,

  /// A short field for a number, bold and centred, 76px wide.
  number,

  /// The title of a task: larger and bold.
  title,
}

/// A well sunk into the page: you type into it.
class ArcadeTextInput extends StatefulWidget {
  const ArcadeTextInput({
    super.key,
    required this.id,
    required this.label,
    this.controller,
    this.initialValue,
    this.onChanged,
    this.onSubmitted,
    this.hint,
    this.hintBefore = false,
    this.spokenHint,
    this.placeholder,
    this.error,
    this.invalidBecause,
    this.hideLabel = false,
    this.pixelLabel = false,
    this.prefix,
    this.action,
    this.beside,
    this.wellWidth,
    this.multiline = false,
    this.password = false,
    this.revealed = false,
    this.look = TextInputLook.plain,
    this.enabled = true,
    this.busy = false,
    this.readOnly = false,
    this.focusNode,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.inputFormatters,
    this.autocorrect = true,
    this.preview,
  }) : assert(controller == null || initialValue == null, 'Give the text to the controller.');

  /// Its name for tests: `field.<id>`.
  final String id;
  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Short help shown with the field.
  final String? hint;
  final bool hintBefore;

  /// Help that only a screen reader needs, because the [placeholder] shows it: how to write a date.
  final String? spokenHint;
  final String? placeholder;

  /// What is wrong, in plain words, in a note under the field. A screen reader hears it when it appears.
  final String? error;

  /// What is wrong, when a note above the fields says it for all of them. The field is marked as wrong and a screen reader
  /// hears the reason with it. Nothing is drawn here.
  final String? invalidBecause;

  /// The label is read but not drawn, when the words around the field already say what it is.
  final bool hideLabel;

  /// The small cabinet label in place of the bold one.
  final bool pixelLabel;
  final ArcadeIcons? prefix;

  /// A small key beside the field (Show or Hide on a password).
  final Widget? action;

  /// What stands right after a short field: its unit, in words or as a select. It goes on to the next line when it lacks
  /// room.
  final Widget? beside;

  /// The width of the well, when it does not fill its place.
  final double? wellWidth;

  /// Three lines at first; it grows to eight, then scrolls.
  final bool multiline;

  /// A secret: a phone's keyboard may not learn it or suggest words for it, also while it is [revealed].
  final bool password;

  /// The letters of a [password] show.
  final bool revealed;
  final TextInputLook look;
  final bool enabled;

  /// The request of the form is on its way: it can be read and keeps focus, but does not change.
  final bool busy;

  /// A value to copy, never to change. It looks like any other field. The focus, and the click that gives it, select all
  /// of the text.
  final bool readOnly;
  final FocusNode? focusNode;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final bool autocorrect;
  final PreviewState? preview;

  @override
  State<ArcadeTextInput> createState() => _ArcadeTextInputState();
}

class _ArcadeTextInputState extends State<ArcadeTextInput> {
  TextEditingController? _ownController;
  TextEditingController get _controller =>
      widget.controller ?? (_ownController ??= TextEditingController(text: widget.initialValue));
  FocusNode? _ownNode;
  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode());
  bool _hovered = false;
  bool _focused = false;
  BrowserField? _browser;
  late BrowserText _browserText;

  bool get _isReadOnly => widget.busy || widget.readOnly;

  /// What Flutter's own field was last told. See [didUpdateWidget].
  late bool _locked = _isReadOnly;

  /// The press that is going on began on a [ArcadeTextInput.readOnly] field without the focus.
  bool _pressGivesFocus = false;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(ArcadeTextInput old) {
    super.didUpdateWidget(old);
    final same =
        old.controller == widget.controller &&
        old.focusNode == widget.focusNode &&
        old.id == widget.id &&
        old.autofillHints?.firstOrNull == widget.autofillHints?.firstOrNull;
    if (!same) {
      _browser?.dispose();
      _browserText.dispose();
      _bind();
    }
    _browserText.readOnly = _isReadOnly;
    if (_isReadOnly || !kIsWeb) {
      _locked = _isReadOnly;
    } else if (_locked) {
      // One frame later. An answer often ends the wait and moves the focus to the field that is wrong at the same time.
      // The engine cannot change a field that it is still giving the focus to: it would stay read-only.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _locked && !_isReadOnly) setState(() => _locked = false);
      });
    }
  }

  /// A field that a password manager can fill needs the help of [BrowserField].
  void _bind() {
    final hint = widget.preview == null ? widget.autofillHints?.firstOrNull : null;
    _browser = hint == null
        ? null
        : BrowserField(
            id: 'field.${widget.id}',
            hint: hint,
            controller: _controller,
            node: _node,
            onFilled: (text) => widget.onChanged?.call(text),
          );
    _browserText = BrowserText(
      id: 'field.${widget.id}',
      controller: _controller,
      node: _node,
      writes: hint == null && !widget.password,
      readOnly: _isReadOnly,
    );
  }

  @override
  void dispose() {
    _browser?.dispose();
    _browserText.dispose();
    _ownController?.dispose();
    _ownNode?.dispose();
    super.dispose();
  }

  /// Flutter's own field waits for the release. A browser's mouse gives the focus as its button goes down; a finger may
  /// still be on its way to scroll.
  void _onDown(PointerDownEvent event) {
    _pressGivesFocus = widget.readOnly && !_node.hasFocus;
    final isMouse = event.kind == PointerDeviceKind.mouse && event.buttons == kPrimaryButton;
    if (!isMouse || !widget.enabled || widget.preview != null) return;
    PageTextFocus.hold(event);
    _node.requestFocus();
  }

  void _onFocus(bool focused) {
    setState(() => _focused = focused);
    // As in a browser: the Tab key selects the text of one line. The app that moves the focus to a field leaves the caret
    // where it was, so that the person goes on typing there.
    final byTab = HardwareKeyboard.instance.isLogicalKeyPressed(LogicalKeyboardKey.tab) && !widget.multiline;
    if (focused && (widget.readOnly || byTab)) _selectAll();
  }

  /// Flutter puts the caret at the place of the press first.
  void _onTap() {
    if (_pressGivesFocus) _selectAll();
  }

  void _selectAll() => _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final off = !widget.enabled || widget.busy;
    final focused = widget.preview == PreviewState.focus || _focused;
    final text = switch (widget.look) {
      TextInputLook.plain => widget.multiline ? type.text(16, height: 1.45) : type.body,
      TextInputLook.number => type.bodyStrong,
      TextInputLook.title => type.text(18, bold: true),
    };

    final hint = widget.hint == null ? null : ArcadeText(widget.hint!, style: type.small);
    final label = ExcludeSemantics(
      // The field says it. As with a browser's label, a press on it goes to the field.
      child: GestureDetector(
        onTap: widget.enabled ? _node.requestFocus : null,
        child: widget.pixelLabel
            ? ArcadeText(widget.label.toUpperCase(), style: type.label)
            : ArcadeText(widget.label, style: type.fieldLabel),
      ),
    );

    Widget well = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerDown: _onDown,
        onPointerUp: PageTextFocus.release,
        onPointerCancel: PageTextFocus.release,
        child: Face(
          look: FaceLook(
            face: colors.surfaceWell,
            edge: off
                ? colors.borderLine
                : focused
                ? colors.stateLit
                : _hovered || widget.preview == PreviewState.hover
                ? colors.textFaint
                : colors.borderKey,
            shadows: [if (!off) CssShadow(const Offset(3, 3), colors.wellShadow, inset: true)],
          ),
          ringed: focused,
          minHeight: widget.multiline ? 96 : 44,
          child: Stack(
            children: [
              // One node with the name and the text: apart, a screen reader would find a field without a name.
              MergeSemantics(
                child: Semantics(
                  identifier: 'field.${widget.id}',
                  label: widget.label,
                  hint: [?widget.hint, ?widget.spokenHint, ?widget.error, ?widget.invalidBecause].join(' '),
                  enabled: widget.enabled,
                  validationResult: widget.error == null && widget.invalidBecause == null
                      ? SemanticsValidationResult.none
                      : SemanticsValidationResult.invalid,
                  child: TextField(
                    controller: _controller,
                    focusNode: _node,
                    autofocus: widget.autofocus,
                    enabled: widget.enabled,
                    readOnly: _locked,
                    selectAllOnFocus: false,
                    onTap: widget.readOnly ? _onTap : null,
                    canRequestFocus: widget.enabled && widget.preview == null,
                    onChanged: widget.onChanged,
                    onSubmitted: widget.onSubmitted,
                    obscureText: widget.password && !widget.revealed,
                    minLines: widget.multiline ? 3 : 1,
                    maxLines: widget.multiline ? 8 : 1,
                    style: text.copyWith(color: off ? colors.textOff : null),
                    strutStyle: StrutStyle.disabled,
                    textAlign: widget.look == TextInputLook.number ? TextAlign.center : TextAlign.start,
                    keyboardType: widget.keyboardType ?? (widget.multiline ? TextInputType.multiline : null),
                    // In a browser, any action that sends makes Flutter open the text connection again after Enter. The
                    // engine then takes the browser's focus away: the ring stays, and typing goes nowhere.
                    textInputAction:
                        kIsWeb && !widget.multiline && (widget.onSubmitted != null || widget.textInputAction == null)
                        ? TextInputAction.unspecified
                        : widget.textInputAction,
                    textCapitalization: widget.textCapitalization,
                    autofillHints: widget.autofillHints,
                    inputFormatters: widget.inputFormatters,
                    autocorrect: widget.autocorrect && !widget.password,
                    enableSuggestions: !widget.password,
                    enableIMEPersonalizedLearning: !widget.password,
                    // iOS would send a curly quote or a long dash instead of what the member types.
                    smartQuotesType: widget.password ? SmartQuotesType.disabled : null,
                    smartDashesType: widget.password ? SmartDashesType.disabled : null,
                    cursorWidth: 1,
                    // Above a phone's keyboard the whole field shows, with its label and its ring, not the caret only.
                    scrollPadding: EdgeInsets.fromLTRB(20, 48, 20, widget.multiline ? 84 : 28),
                    cursorHeight: FontHeight.of(text, MediaQuery.textScalerOf(context)).total,
                    cursorColor: colors.textStrong,
                    mouseCursor: off ? SystemMouseCursors.forbidden : null,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.fromLTRB(widget.prefix == null ? 12 : 38, 9, 12, 9),
                      // An example, not a part of the name, and no text of the page to select: a long press beside the
                      // field took it, and the field lost the focus.
                      hint: widget.placeholder == null
                          ? null
                          : ExcludeSemantics(
                              child: SelectionContainer.disabled(
                                child: Text(
                                  widget.placeholder!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.copyWith(color: colors.textFaint),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              if (widget.prefix case final prefix?)
                Positioned(
                  left: 11,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Center(child: ArcadeIcon(prefix, size: 16, color: colors.textFaint)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final wellWidth = widget.wellWidth ?? (widget.look == TextInputLook.number ? 76 : null);
    if (wellWidth != null) well = SizedBox(width: wellWidth, child: well);
    well = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: _onFocus,
      child: well,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            if (!widget.hideLabel) label,
            if (widget.hintBefore) ?hint,
            if (widget.action case final action?)
              Row(
                mainAxisSize: wellWidth == null ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Flexible(fit: wellWidth == null ? FlexFit.tight : FlexFit.loose, child: well),
                  Padding(
                    padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                    // Whatever its size, the key is as tall as the field.
                    child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: action),
                  ),
                ],
              )
            else if (widget.beside case final beside?)
              Wrap(spacing: 10, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [well, beside])
            else
              well,
            if (!widget.hintBefore) ?hint,
          ],
        ),
        // It is there before its first error, so that a screen reader hears the error arrive.
        NoteRegion(
          id: 'field.${widget.id}',
          child: widget.error == null ? null : Note(widget.error!, look: NoteLook.field),
        ),
      ],
    );
  }
}
