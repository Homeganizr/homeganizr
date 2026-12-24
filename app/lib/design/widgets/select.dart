import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/open_lists.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

@immutable
class SelectOption {
  const SelectOption(this.value, [String? label]) : label = label ?? value;

  final String value;
  final String label;
}

/// You press a select, so it is raised like a key. Its list is drawn by the app and is the same on every device.
///
/// Closed: Space, Enter and the up and down arrows open the list. Open: the arrows, Home, End and letters move in it,
/// Enter and Space choose, Escape closes it and changes nothing.
class ArcadeSelect extends StatefulWidget {
  const ArcadeSelect({
    super.key,
    required this.id,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.block = false,
    this.busy = false,
    this.invalidBecause,
    this.focusNode,
    this.preview,
  });

  /// Its name for tests: `select.<id>`, and `select.<id>.<value>` for each option of the open list.
  final String id;

  /// What a screen reader says before the value. It is not shown.
  final String label;
  final List<SelectOption> options;
  final String value;

  /// Null: disabled.
  final ValueChanged<String>? onChanged;

  /// Fills the width it is given.
  final bool block;
  final bool busy;

  /// Why the choice was refused, when the screen shows it elsewhere: a screen reader hears it here too.
  final String? invalidBecause;
  final FocusNode? focusNode;
  final PreviewState? preview;

  @override
  State<ArcadeSelect> createState() => _ArcadeSelectState();
}

class _ArcadeSelectState extends State<ArcadeSelect> {
  final _portal = OverlayPortalController();
  final _list = ScrollController();
  final _region = Object();
  int _at = 0;
  String _typed = '';
  Timer? _typedEnds;
  double _rowHeight = 44;

  bool get _open => _portal.isShowing;
  int get _chosen => widget.options.indexWhere((option) => option.value == widget.value);

  @override
  void didUpdateWidget(ArcadeSelect old) {
    super.didUpdateWidget(old);
    if (_open && (widget.busy || widget.onChanged == null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _hide() : null);
    }
    if (_at >= widget.options.length) _at = 0;
  }

  @override
  void dispose() {
    _typedEnds?.cancel();
    OpenLists.remove(_hide);
    _list.dispose();
    super.dispose();
  }

  void _show() {
    if (_open || widget.options.isEmpty) return;
    setState(() => _at = math.max(0, _chosen));
    _portal.show();
    OpenLists.add(_hide);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bringIntoView(centred: true));
  }

  void _hide() {
    if (!_open) return;
    OpenLists.remove(_hide);
    setState(_portal.hide);
  }

  void _choose(int index) {
    final value = widget.options[index].value;
    _hide();
    if (value != widget.value) widget.onChanged?.call(value);
  }

  void _moveTo(int index) {
    setState(() => _at = index.clamp(0, widget.options.length - 1));
    _bringIntoView();
  }

  void _bringIntoView({bool centred = false}) {
    if (!_list.hasClients) return;
    final position = _list.position;
    final top = _at * _rowHeight;
    final bottom = top + _rowHeight;
    var to = position.pixels;
    if (centred) {
      to = top - (position.viewportDimension - _rowHeight) / 2;
    } else if (top < to) {
      to = top;
    } else if (bottom > to + position.viewportDimension) {
      to = bottom - position.viewportDimension;
    }
    _list.jumpTo(to.clamp(0, position.maxScrollExtent));
  }

  KeyEventResult _onKey(KeyEvent event) {
    final key = event.logicalKey;
    final down = key == LogicalKeyboardKey.arrowDown;
    final up = key == LogicalKeyboardKey.arrowUp;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (!_open) {
      if (!down && !up) return KeyEventResult.ignored;
      if (!widget.busy) _show();
      return KeyEventResult.handled;
    }
    if (down || up) {
      _moveTo(_at + (down ? 1 : -1));
    } else if (key == LogicalKeyboardKey.home) {
      _moveTo(0);
    } else if (key == LogicalKeyboardKey.end) {
      _moveTo(widget.options.length - 1);
    } else if (key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.pageUp) {
      _moveTo(_at + (key == LogicalKeyboardKey.pageDown ? 6 : -6));
    } else if (key == LogicalKeyboardKey.escape) {
      _hide();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        (key == LogicalKeyboardKey.space && _typed.isEmpty)) {
      _choose(_at);
    } else if (key == LogicalKeyboardKey.tab) {
      _choose(_at);
      return KeyEventResult.ignored;
    } else if (event.character case final typed? when typed.trim().isNotEmpty || _typed.isNotEmpty) {
      _find(typed);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Goes to the next option that starts with what was typed, or that has a word that does ("par" for "Europe/Paris").
  void _find(String typed) {
    _typed += typed.toLowerCase();
    _typedEnds?.cancel();
    _typedEnds = Timer(const Duration(milliseconds: 800), () => _typed = '');
    bool starts(int i) => widget.options[i].label.toLowerCase().startsWith(_typed);
    bool hasWord(int i) => widget.options[i].label.toLowerCase().contains(RegExp('[ /_-]${RegExp.escape(_typed)}'));
    final from = _typed.length == 1 ? _at + 1 : _at;
    final order = [for (var i = 0; i < widget.options.length; i++) (from + i) % widget.options.length];
    final found = order.where(starts).firstOrNull ?? order.where(hasWord).firstOrNull;
    if (found != null) _moveTo(found);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final off = widget.onChanged == null || widget.busy;
    final style = context.type.bodyStrong;
    final scaler = MediaQuery.textScalerOf(context);
    _rowHeight = math.max(44, scaler.scale(16) * 1.5 + 12);
    final value = widget.options.where((option) => option.value == widget.value).firstOrNull?.label ?? '';
    // A key that is as wide as its longest option does not change width with the choice.
    final width = widget.block
        ? null
        : widget.options.fold(0.0, (widest, option) => math.max(widest, naturalWidth(context, option.label, style)));

    final select = OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _buildList,
      child: TapRegion(
        groupId: _region,
        onTapOutside: (_) => _hide(),
        child: Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: Pressable(
            onPressed: widget.onChanged == null ? null : () => _open ? _hide() : _show(),
            busy: widget.busy,
            focusNode: widget.focusNode,
            preview: widget.preview,
            onKey: _onKey,
            onFocusChange: (focused) => focused ? null : _hide(),
            semantics: (onTap) => SemanticsProperties(
              identifier: 'select.${widget.id}',
              label: widget.label,
              value: value,
              button: true,
              enabled: !off,
              expanded: _open,
              hint: widget.invalidBecause,
              validationResult: widget.invalidBecause == null
                  ? SemanticsValidationResult.none
                  : SemanticsValidationResult.invalid,
              onTap: onTap,
            ),
            builder: (context, state) {
              const down = Offset(ArcadeDepth.md, ArcadeDepth.md);
              // A browser fades a select that is off, and not one that is busy.
              Color faded(Color color) => widget.onChanged == null ? color.withValues(alpha: 0.7) : color;
              final look = off
                  ? FaceLook(face: faded(colors.surfaceCard), edge: faded(colors.borderLine), shift: down)
                  : FaceLook(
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
              final text = ArcadeText(
                value,
                maxLines: 1,
                style: style.copyWith(color: off ? faded(colors.textOff) : null),
              );
              return Face(
                look: look,
                ringed: state.focused,
                minHeight: 44,
                padding: const EdgeInsets.only(left: 12, right: 10),
                child: Row(
                  mainAxisSize: widget.block ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    if (widget.block)
                      Expanded(child: text)
                    else
                      Flexible(
                        child: SizedBox(width: width, child: text),
                      ),
                    const SizedBox(width: 16),
                    CustomPaint(
                      size: const Size(14, 10),
                      painter: SvgPathPainter(_arrow, colors.stateLit, grid: const Size(14, 10)),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    // The screen or the dialog closes the list ([OpenLists]).
    return PopScope(canPop: !_open, child: select);
  }

  static const _arrow = 'M0 0h4v2h2v2h2V2h2V0h4v2h-2v2h-2v2H8v2H6V6H4V4H2V2H0z';

  Widget _buildList(BuildContext context, OverlayChildLayoutInfo info) {
    final colors = context.colors;
    const edge = 8.0;
    final at = MatrixUtils.transformPoint(info.childPaintTransform, Offset.zero);
    final keySize = Size(info.childSize.width - ArcadeDepth.md, info.childSize.height - ArcadeDepth.md);
    final area = MediaQuery.paddingOf(context) + MediaQuery.viewInsetsOf(context) + const EdgeInsets.all(edge);
    final below = info.overlaySize.height - area.bottom - (at.dy + keySize.height + 10);
    final above = at.dy - area.top - 6;
    final wanted = math.min(widget.options.length * _rowHeight + 4, 320.0);
    final goesUp = below < wanted && above > below;
    final height = math.min(wanted, math.max(_rowHeight + 4, goesUp ? above : below));
    final widest = info.overlaySize.width - area.horizontal - ArcadeDepth.md;
    final width = math.min(math.max(keySize.width, 160), widest).toDouble();
    final left = at.dx.clamp(area.left, math.max(area.left, info.overlaySize.width - area.right - width - 4));

    return Positioned(
      left: left.toDouble(),
      top: goesUp ? at.dy - 6 - height : at.dy + keySize.height + 10,
      width: width,
      height: height,
      // The list lies over the page, outside its text. In a browser, a press outside the text of a page takes the focus
      // from everything in that page. The select would lose it as the button goes down, and the list would close before
      // the button comes up. So for the page's text, which has this group, the list counts as inside.
      child: TapRegion(
        groupId: SelectableRegion,
        child: TapRegion(
          groupId: _region,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            role: SemanticsRole.menu,
            identifier: 'select.${widget.id}.list',
            label: widget.label,
            child: Face(
              look: FaceLook(
                face: colors.surfaceCard,
                edge: colors.borderKey,
                shadows: [CssShadow.slab(ArcadeDepth.md, colors.keySlab)],
              ),
              child: ListView.builder(
                controller: _list,
                padding: EdgeInsets.zero,
                itemExtent: _rowHeight,
                itemCount: widget.options.length,
                itemBuilder: (context, index) => _option(context, index),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _option(BuildContext context, int index) {
    final colors = context.colors;
    final option = widget.options[index];
    final chosen = option.value == widget.value;
    return Semantics(
      container: true,
      identifier: 'select.${widget.id}.${option.value}',
      role: SemanticsRole.menuItemRadio,
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      enabled: true,
      label: option.label,
      onTap: () => _choose(index),
      child: ExcludeSemantics(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (_) => _at == index ? null : setState(() => _at = index),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _choose(index),
            child: ColoredBox(
              color: index == _at ? colors.surfaceKey : colors.none,
              child: Row(
                children: [
                  // The lamp of the option cards: lit on the choice.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox.square(
                      dimension: 8,
                      child: ColoredBox(color: chosen ? colors.stateLit : colors.none),
                    ),
                  ),
                  Expanded(
                    child: ArcadeText(
                      option.label,
                      maxLines: 1,
                      style: context.type.bodyStrong.copyWith(color: chosen ? colors.stateLit : null),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
