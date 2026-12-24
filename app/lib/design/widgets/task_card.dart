import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/flex_wrap.dart';
import '../base/pressable.dart';
import '../theme.dart';
import '../tokens.dart';
import 'button.dart';
import 'checkbox.dart';
import 'time_plate.dart';
import 'undo_row.dart';

enum TaskCardStatus { open, done, donePending, discardedPending }

/// A task row: the complete control, the title, one plain line, the chips and a quiet Discard key.
///
/// It holds no task logic. The date is said in words and nothing changes colour because of it.
class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.id,
    required this.title,
    required this.checkLabel,
    this.url,
    this.onOpen,
    this.time,
    this.meta,
    this.chips = const [],
    this.status = TaskCardStatus.open,
    this.onCheckedChange,
    this.discardLabel,
    this.discardSemanticLabel,
    this.onDiscard,
    this.undo,
    this.compact = false,
    this.leaving = false,
    this.onGone,
    this.busy = false,
    this.plain = false,
    this.checkFocusNode,
    this.titleFocusNode,
    this.discardFocusNode,
  }) : assert((onDiscard == null) == (discardLabel == null), 'A Discard key needs its words.');

  /// Its name for tests: `row.<id>`. The controls inside are `checkbox.done.<id>`, `link.task.<id>` and
  /// `button.discard.<id>`.
  final String id;
  final String title;

  /// What a screen reader says of the check: "Done: Water the plants".
  final String checkLabel;

  /// Where the title leads (the task editor).
  final String? url;
  final VoidCallback? onOpen;
  final TimePlate? time;

  /// One plain line: when, and the schedule in words.
  final String? meta;
  final List<Widget> chips;
  final TaskCardStatus status;

  /// Null: the check can be read and not pressed. It looks the same.
  final ValueChanged<bool>? onCheckedChange;
  final String? discardLabel;
  final String? discardSemanticLabel;
  final VoidCallback? onDiscard;

  /// Shown while the row waits, in the two pending states.
  final UndoRow? undo;
  final bool compact;

  /// The row folds away; [onGone] is called when it has. With reduced motion it goes at once.
  final bool leaving;
  final VoidCallback? onGone;

  /// A request about it is on its way: the check and Discard keep focus and do nothing.
  final bool busy;

  /// A row that can only be read (a later date): no check and no Discard. The room of the check stays, so that the
  /// titles line up.
  final bool plain;
  final FocusNode? checkFocusNode;
  final FocusNode? titleFocusNode;
  final FocusNode? discardFocusNode;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final done = status == TaskCardStatus.done || status == TaskCardStatus.donePending;
    final discarded = status == TaskCardStatus.discardedPending;
    final pending = discarded || status == TaskCardStatus.donePending;
    final pad = compact ? 12.0 : 14.0;
    final quiet = done || discarded;
    final showsDiscard = onDiscard != null && status == TaskCardStatus.open && !plain;
    final showsChips = chips.isNotEmpty && !discarded;

    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (time case final time?) Padding(padding: const EdgeInsets.only(bottom: 6), child: time),
        // The title stands in a line of body text, 24px high.
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: _title(context, quiet: quiet, struck: done),
        ),
        if (meta case final meta? when !discarded)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ArcadeText(meta, style: type.small.copyWith(color: done ? colors.textFaint : null)),
          ),
        if (showsChips || showsDiscard)
          Padding(
            padding: EdgeInsets.only(top: compact ? 8 : 10),
            child: FlexWrap(
              columnGap: 8,
              rowGap: 8,
              children: [
                if (showsChips)
                  Opacity(
                    opacity: done ? 0.6 : 1,
                    child: FlexWrap(columnGap: 6, rowGap: 6, children: chips),
                  ),
                if (showsDiscard)
                  FlexItem(
                    pushToEnd: true,
                    child: Padding(
                      padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                      child: ArcadeButton(
                        id: 'discard.$id',
                        label: discardLabel!,
                        semanticLabel: discardSemanticLabel,
                        variant: ButtonVariant.discard,
                        size: ButtonSize.sm,
                        busy: busy,
                        ignoreSecondClick: true,
                        focusNode: discardFocusNode,
                        onPressed: onDiscard,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );

    final card = Face(
      look: FaceLook(
        face: quiet ? colors.none : colors.surfaceCard,
        edge: discarded
            ? colors.textFaint
            : status == TaskCardStatus.donePending
            ? colors.stateLit
            : colors.borderLine,
        dashed: discarded,
        radius: ArcadeRadius.md,
      ),
      motion: const FaceMotion(edge: Duration(milliseconds: 200)),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.all(pad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: pad == 12 ? 12 : 14,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Padding(
                    padding: EdgeInsets.only(left: 36 + (compact ? 12 : 14)),
                    child: text,
                  ),
                ),
                if (pending) ?undo,
              ],
            ),
          ),
          if (!plain && !discarded)
            Positioned(
              left: pad - ArcadeCheckbox.inset,
              top: pad - ArcadeCheckbox.inset,
              child: ArcadeCheckbox(
                id: 'done.$id',
                label: checkLabel,
                checked: done,
                busy: busy,
                skipTraversal: pending,
                ignoreSecondClick: true,
                focusNode: checkFocusNode,
                onChanged: onCheckedChange ?? (_) {},
              ),
            ),
          if (pending && undo != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: UndoBar(color: discarded ? colors.textFaint : colors.stateLit, frozenAt: undo!.frozenAt),
            ),
        ],
      ),
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'row.$id',
      child: _Leaving(leaving: leaving, onGone: onGone, child: card),
    );
  }

  Widget _title(BuildContext context, {required bool quiet, required bool struck}) {
    final colors = context.colors;
    final style = context.type.taskTitle.copyWith(color: quiet ? colors.textFaint : null);
    // Just under the middle of the small letters, where a browser strikes a text through.
    final strike = TextRule(colors.textFaint, fromBaseline: -0.37);
    if (onOpen == null) return ArcadeText(title, style: style, rule: struck ? strike : null);
    return Pressable(
      onPressed: onOpen,
      keys: PressKeys.link,
      selectable: true,
      focusNode: titleFocusNode,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.task.$id',
        label: title,
        link: true,
        linkUrl: url == null ? null : Uri.parse(url!),
        onTap: onTap,
      ),
      builder: (context, state) => LinkRing(
        focused: state.focused,
        child: ArcadeText(
          title,
          style: style,
          rule: state.hovered
              ? TextRule(colors.stateLit, fromBaseline: 4 / 17)
              : struck
              ? strike
              : null,
        ),
      ),
    );
  }
}

/// The focus ring around a text that is a link.
class LinkRing extends StatelessWidget {
  const LinkRing({super.key, required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: focused
        ? FacePainter(
            FaceLook(face: context.colors.none, edge: context.colors.none, edgeWidth: 0, radius: 0),
            ring: context.colors.focusRing,
          )
        : null,
    child: child,
  );
}

/// Folds a row away: its height and its opacity run down together.
class _Leaving extends StatefulWidget {
  const _Leaving({required this.leaving, required this.child, this.onGone});

  final bool leaving;
  final VoidCallback? onGone;
  final Widget child;

  @override
  State<_Leaving> createState() => _LeavingState();
}

class _LeavingState extends State<_Leaving> with SingleTickerProviderStateMixin {
  /// The row that begins to fold away is the same one: its controls keep the focus, and its bar stays empty.
  final _child = GlobalKey();

  late final _left = AnimationController(vsync: this, duration: ArcadeMotion.leave, value: 1)
    ..addStatusListener((status) {
      if (status.isDismissed) widget.onGone?.call();
    });
  late final _curved = CurvedAnimation(
    parent: _left,
    curve: Curves.easeIn.flipped,
    reverseCurve: Curves.easeIn.flipped,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _go();
  }

  @override
  void didUpdateWidget(_Leaving old) {
    super.didUpdateWidget(old);
    if (widget.leaving != old.leaving) _go();
  }

  void _go() {
    if (!widget.leaving) {
      _left.value = 1;
    } else if (context.reducedMotion) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _left.value = 0 : null);
    } else if (_left.value == 1) {
      _left.reverse().ignore();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _left.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: _child, child: widget.child);
    if (!widget.leaving) return child;
    return FadeTransition(
      opacity: _curved,
      child: SizeTransition(sizeFactor: _curved, alignment: Alignment.topCenter, child: child),
    );
  }
}
