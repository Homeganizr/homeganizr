import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../base/arcade_text.dart';
import '../base/bleed.dart';
import '../base/face.dart';
import '../base/flex_wrap.dart';
import '../base/mouse_scroll.dart';
import '../base/pressable.dart';
import '../theme.dart';
import '../tokens.dart';
import 'chip.dart';
import 'choice_keys.dart';
import 'type.dart';

@immutable
class SegmentedOption {
  const SegmentedOption(
    this.value,
    this.label, {
    this.semanticLabel,
    this.example,
    this.mark,
    this.disabled = false,
    this.maxWidth = double.infinity,
    this.preview,
  });

  final String value;

  /// What is drawn on the key.
  final String label;

  /// The whole word when the label is short ("Monday" for "Mo").
  final String? semanticLabel;

  /// A short example under the label.
  final String? example;

  /// The colour that the option stands for, as a small square before the label.
  final MemberColor? mark;
  final bool disabled;

  /// For a name that may be long. A longer [label] is cut with an ellipsis: the mouse and the keyboard focus show it
  /// whole, and a screen reader says it whole.
  final double maxWidth;
  final PreviewState? preview;
}

enum SegmentedLook {
  /// Keys as wide as their words; they go on to the next line.
  normal,

  /// Keys that share the width equally.
  fill,

  /// Keys for the days of the week, on one line. Where seven do not fit, four stand over three.
  days,
}

/// A row of separate keys. The chosen one is latched down and lit; the others stand proud.
///
/// One choice is a radio group: arrow keys move the choice. [SegmentedControl.multiple] is a group of checkboxes.
class SegmentedControl extends StatefulWidget {
  const SegmentedControl({
    super.key,
    required this.id,
    required this.legend,
    required this.options,
    required this.value,
    required ValueChanged<String> this.onChanged,
    this.hideLegend = false,
    this.small = false,
    this.look = SegmentedLook.normal,
    this.scroll = false,
    this.busy = false,
    this.reselect = false,
    this.tall = false,
    this.keys,
  }) : values = const {},
       onValuesChanged = null;

  const SegmentedControl.multiple({
    super.key,
    required this.id,
    required this.legend,
    required this.options,
    required this.values,
    required ValueChanged<Set<String>> this.onValuesChanged,
    this.hideLegend = false,
    this.small = false,
    this.look = SegmentedLook.normal,
    this.scroll = false,
    this.busy = false,
  }) : value = null,
       onChanged = null,
       reselect = false,
       tall = false,
       keys = null;

  /// Its name for tests: `choice.<id>`, and `choice.<id>.<value>` for each key.
  final String id;

  /// Names the group. Shown as a small label unless [hideLegend].
  final String legend;
  final bool hideLegend;
  final List<SegmentedOption> options;
  final String? value;
  final ValueChanged<String>? onChanged;
  final Set<String> values;
  final ValueChanged<Set<String>>? onValuesChanged;
  final bool small;

  /// The [small] keys are as tall as a finger needs: for a form.
  final bool tall;
  final SegmentedLook look;

  /// One line that scrolls sideways; an edge with more keys behind it fades. For the filter keys.
  final bool scroll;

  /// A request about it is on its way: the choice cannot change and stays lit.
  final bool busy;

  /// A press on the chosen key calls [onChanged] too.
  final bool reselect;

  /// The focus of its keys, for a screen that moves the focus to one of them. Whoever makes it disposes of it.
  final ChoiceKeys? keys;

  @override
  State<SegmentedControl> createState() => _SegmentedControlState();
}

class _SegmentedControlState extends State<SegmentedControl> {
  ChoiceKeys? _ownKeys;
  ChoiceKeys get _keys => widget.keys ?? (_ownKeys ??= ChoiceKeys());
  final _scroll = ScrollController();

  bool get _multiple => widget.onValuesChanged != null;
  bool _isOn(String value) => _multiple ? widget.values.contains(value) : widget.value == value;

  @override
  void dispose() {
    _ownKeys?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _choose(String value) {
    if (widget.busy) return;
    if (_multiple) {
      widget.onValuesChanged!(
        widget.values.contains(value) ? ({...widget.values}..remove(value)) : {...widget.values, value},
      );
    } else if (widget.reselect || widget.value != value) {
      widget.onChanged!(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    final withExamples = options.any((option) => option.example != null);
    final open = [
      for (final option in options)
        if (!option.disabled && option.preview == null) option.value,
    ];
    final stop = ChoiceKeys.tabStop(open, widget.value);
    final keys = [for (final option in options) _key(context, option, open, stop, withExamples: withExamples)];
    const slabRoom = EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md);

    final Widget row;
    if (widget.scroll) {
      row = _ScrollRow(
        controller: _scroll,
        child: Padding(
          padding: slabRoom,
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: keys),
        ),
      );
    } else if (widget.look == SegmentedLook.days) {
      row = Padding(
        padding: slabRoom,
        child: _DayRows(labels: [for (final o in options) o.label], keys: keys),
      );
    } else if (widget.look == SegmentedLook.fill) {
      row = Padding(
        padding: slabRoom,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [for (final key in keys) Expanded(child: key)],
          ),
        ),
      );
    } else {
      row = Padding(
        padding: slabRoom,
        child: FlexWrap(
          columnGap: 8,
          rowGap: 10,
          align: CrossAxisAlignment.stretch,
          children: [
            for (final key in keys)
              withExamples ? FlexItem(basis: 140, grow: true, maxWidth: 220, child: key) : FlexItem(child: key),
          ],
        ),
      );
    }

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'choice.${widget.id}',
      role: _multiple ? SemanticsRole.none : SemanticsRole.radioGroup,
      label: widget.legend,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.hideLegend)
            Padding(
              // The label stands in a line of body text, 24px high, 10px above the keys.
              padding: const EdgeInsets.only(top: 5, bottom: 13.5),
              child: ExcludeSemantics(child: SmallLabel(widget.legend)),
            ),
          row,
        ],
      ),
    );
  }

  Widget _key(
    BuildContext context,
    SegmentedOption option,
    List<String> open,
    String? stop, {
    required bool withExamples,
  }) {
    final colors = context.colors;
    final type = context.type;
    final on = _isOn(option.value);
    final off = option.disabled || (widget.busy && !on);
    final key = Builder(
      builder: (context) => Pressable(
        onPressed: option.disabled ? null : () => _choose(option.value),
        busy: widget.busy,
        keys: PressKeys.toggle,
        focusNode: _keys.nodeOf(option.value),
        skipTraversal: !_multiple && option.value != stop,
        preview: option.preview,
        onKey: _multiple || widget.busy ? null : (event) => _keys.onKey(event, option.value, open, _choose),
        onFocusChange: widget.scroll ? (focused) => focused ? _reveal(context) : null : null,
        semantics: (onTap) => SemanticsProperties(
          identifier: 'choice.${widget.id}.${option.value}',
          label: [option.semanticLabel ?? option.label, ?option.example].join(' '),
          checked: on,
          inMutuallyExclusiveGroup: _multiple ? null : true,
          enabled: !option.disabled && !widget.busy,
          onTap: onTap,
        ),
        builder: (context, state) {
          final ink = off
              ? colors.textOff
              : on
              ? colors.stateLit
              : colors.textStrong;
          final style = widget.look == SegmentedLook.days
              ? type.display(13, height: 1.5, color: ink)
              : type.text(widget.small ? 14 : 15, bold: true, color: ink);
          final label = option.maxWidth.isFinite
              ? ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: option.maxWidth),
                  child: ArcadeText(option.label, style: style, maxLines: 1),
                )
              : ArcadeText(option.label, style: style, textAlign: TextAlign.center);
          final mark = option.mark;
          final marked = mark == null
              ? label
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Opacity(
                      opacity: option.disabled ? 0.4 : 1,
                      child: ColoredBox(color: mark.of(colors), child: const SizedBox.square(dimension: 14)),
                    ),
                    Flexible(child: label),
                  ],
                );
          final EdgeInsets padding;
          if (widget.look == SegmentedLook.days) {
            padding = EdgeInsets.zero;
          } else if (withExamples) {
            padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 8);
          } else {
            padding = EdgeInsets.symmetric(horizontal: widget.small ? 11 : 14);
          }
          return Face(
            look: latchedLook(colors, state, on: on, off: off),
            ringed: state.focused,
            minHeight: withExamples
                ? 58
                : widget.tall
                ? 44
                : widget.small
                ? 34
                : 40,
            padding: padding,
            child: Align(
              widthFactor: withExamples || widget.look == SegmentedLook.fill ? null : 1,
              heightFactor: 1,
              child: option.example == null
                  ? marked
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 3,
                      children: [
                        label,
                        ArcadeText(
                          option.example!,
                          textAlign: TextAlign.center,
                          style: type.pixel(
                            12,
                            height: 1.5,
                            color: off
                                ? colors.textOff
                                : on
                                ? colors.stateSoft
                                : colors.textDim,
                          ),
                        ),
                      ],
                    ),
            ),
          );
        },
      ),
    );
    final cut =
        option.maxWidth.isFinite &&
        naturalWidth(context, option.label, type.text(widget.small ? 14 : 15, bold: true)) > option.maxWidth;
    if (!cut) return key;
    return Tooltip(
      message: option.label,
      excludeFromSemantics: true,
      // A finger rests on a key to press it.
      triggerMode: TooltipTriggerMode.manual,
      showOnFocus: true,
      waitDuration: const Duration(milliseconds: 500),
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceWell,
        border: Border.all(color: colors.borderKey, width: 2),
        borderRadius: BorderRadius.circular(ArcadeRadius.sm),
      ),
      textStyle: type.text(14, color: colors.textStrong),
      child: key,
    );
  }

  /// Brings the focused key into view, clear of the edge that fades.
  void _reveal(BuildContext key) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final box = key.findRenderObject()! as RenderBox;
    final row = position.context.storageContext.findRenderObject()! as RenderBox;
    final left = box.localToGlobal(Offset.zero, ancestor: row).dx;
    final right = left + box.size.width;
    final by = left < _ScrollRow.fade
        ? left - _ScrollRow.fade
        : right > row.size.width - _ScrollRow.fade
        ? right - row.size.width + _ScrollRow.fade
        : 0.0;
    if (by != 0) position.jumpTo((position.pixels + by).clamp(position.minScrollExtent, position.maxScrollExtent));
  }
}

/// The keys of the days: 40px wide where there is room, narrower where a week would not fit on a line otherwise, and on
/// two lines only when a name no longer fits in such a key. No key is ever alone on its line.
class _DayRows extends StatelessWidget {
  const _DayRows({required this.labels, required this.keys});

  static const double _width = 40;
  static const double _gap = 8;
  static const double _narrowGap = 4;

  final List<String> labels;
  final List<Widget> keys;

  @override
  Widget build(BuildContext context) {
    final style = context.type.display(13, height: 1.5);
    // A name and the two edges of its key.
    final needed = labels.fold(0.0, (most, label) => math.max(most, naturalWidth(context, label, style) + 6));
    final full = math.max(_width, needed);
    return LayoutBuilder(
      builder: (context, constraints) {
        double widthAt(double gap) => (constraints.maxWidth - gap * (keys.length - 1)) / keys.length;
        final gap = widthAt(_gap) >= full ? _gap : _narrowGap;
        final oneLine = widthAt(gap) >= needed;
        final width = oneLine ? math.min(full, widthAt(gap).floorToDouble()) : full;
        final perLine = oneLine ? keys.length : (keys.length + 1) ~/ 2;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            for (var at = 0; at < keys.length; at += perLine)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: oneLine ? gap : _gap,
                children: [for (final key in keys.skip(at).take(perLine)) SizedBox(width: width, child: key)],
              ),
          ],
        );
      },
    );
  }
}

/// The look of a key that latches: raised, hovered, pressed, chosen or off. The option cards use it too.
FaceLook latchedLook(ArcadeColors colors, PressState state, {required bool on, required bool off}) {
  const down = Offset(ArcadeDepth.md, ArcadeDepth.md);
  if (on && !off) {
    return FaceLook(
      face: colors.surfaceWell,
      edge: colors.stateLit,
      shift: down,
      shadows: [CssShadow.glow(colors.stateGlow)],
    );
  }
  if (off) return FaceLook(face: colors.surfaceCard, edge: colors.borderLine, shift: down);
  return FaceLook(
    face: colors.surfaceKey,
    edge: colors.borderKey,
    shift: state.pressed
        ? down
        : state.hovered
        ? const Offset(-1, -1)
        : Offset.zero,
    shadows: state.pressed
        ? [CssShadow.slab(0, colors.keySlab)]
        : [
            CssShadow.bevel(colors.keyBevel),
            CssShadow.slab(state.hovered ? ArcadeDepth.md + 1 : ArcadeDepth.md, colors.keySlab),
          ],
  );
}

/// One line of keys that scrolls sideways, also by the wheel and the drag of a mouse ([MouseScroll]). An edge with more keys behind it fades, so that it can be seen.
class _ScrollRow extends StatefulWidget {
  const _ScrollRow({required this.controller, required this.child});

  static const double fade = 32;

  final ScrollController controller;
  final Widget child;

  @override
  State<_ScrollRow> createState() => _ScrollRowState();
}

class _ScrollRowState extends State<_ScrollRow> {
  bool _before = false;
  bool _after = false;

  bool _measure(ScrollMetrics metrics) {
    final before = metrics.pixels > 1;
    final after = metrics.pixels < metrics.maxScrollExtent - 1;
    if (before != _before || after != _after) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _before = before;
            _after = after;
          });
        }
      });
      WidgetsBinding.instance.scheduleFrame();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final keep = context.colors.maskKeep;
    final gone = context.colors.maskFade;
    return Bleed(
      by: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) => _measure(notification.metrics),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) => _measure(notification.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) {
              final edge = (_ScrollRow.fade / rect.width).clamp(0.0, 0.5);
              return LinearGradient(
                colors: [_before ? gone : keep, keep, keep, _after ? gone : keep],
                stops: [0, edge, 1 - edge, 1],
              ).createShader(rect);
            },
            child: MouseScroll(
              controller: widget.controller,
              child: SingleChildScrollView(
                controller: widget.controller,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
