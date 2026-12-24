import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Material, MaterialType;

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/open_lists.dart';
import '../once_guard.dart';
import '../theme.dart';
import '../tokens.dart';
import 'button.dart';
import 'note.dart';
import 'type.dart';

/// The dialog's look: a lit bar, a title, the words and the keys, on a magenta slab. [showArcadeDialog] opens one.
class ArcadeDialog extends StatelessWidget {
  const ArcadeDialog({
    super.key,
    required this.id,
    required this.barLabel,
    required this.title,
    this.children = const [],
    this.note,
    this.actions = const [],
  }) : sheet = null;

  /// A tall dialog for a long list. [sheet] fills it and brings its own scrolling and keys; the words of the bar are
  /// its title.
  const ArcadeDialog.sheet({super.key, required this.id, required String title, required Widget this.sheet})
    : barLabel = title,
      title = title, // ignore: prefer_initializing_formals
      children = const [],
      note = null,
      actions = const [];

  /// Its name for tests: `dialog.<id>`.
  final String id;

  /// The words of the bar, "Delete task".
  final String barLabel;
  final String title;
  final List<Widget> children;

  /// Where a problem is said, under the [children]. It takes no room while it is empty.
  final NoteRegion? note;

  /// The keys. Put the safe choice first: it gets the focus.
  final List<Widget> actions;
  final Widget? sheet;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final window = MediaQuery.sizeOf(context);
    final bar = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: colors.stateLit,
      child: Row(
        spacing: ArcadeSpace.s2,
        children: [
          Expanded(
            child: SmallLabel(barLabel, style: type.pixel(12, height: 1.5, color: colors.textOnLit, bold: true)),
          ),
          Row(
            spacing: 7.5,
            children: [
              for (final _ in [0, 1]) SizedBox.square(dimension: 7, child: ColoredBox(color: colors.textOnLit)),
            ],
          ),
        ],
      ),
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Heading(title, look: HeadingLook.h2),
                  ...children,
                ],
              ),
              ?note,
            ],
          ),
        ),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 22, 22),
            child: Wrap(alignment: WrapAlignment.end, spacing: 14, runSpacing: 14, children: actions),
          ),
      ],
    );
    final isOpen = _OpenDialog.isAbove(context);
    final surface = Face(
      look: FaceLook(
        face: colors.surfaceCard,
        edge: colors.stateLit,
        radius: ArcadeRadius.md,
        shadows: [CssShadow.slab(ArcadeDepth.lg, colors.actionFace)],
      ),
      child: sheet == null
          ? SizedBox(
              width: math.min(440, window.width - 40) - 4,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: window.height - 44),
                child: SingleChildScrollView(child: body),
              ),
            )
          : SizedBox(
              width: math.min(560, window.width - 16 - ArcadeDepth.lg) - 4,
              height: math.min(720, window.height - (window.height <= 500 ? 16 : 40) - ArcadeDepth.lg) - 4,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  bar,
                  Expanded(child: sheet!),
                ],
              ),
            ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'dialog.$id',
      role: isOpen ? SemanticsRole.dialog : null,
      scopesRoute: isOpen ? true : null,
      namesRoute: isOpen ? true : null,
      label: title,
      // In a narrow window the box itself stands in the middle, as in the CSS: the room of its slab, which the frame of the
      // dialog leaves at the right, is at the left too.
      child: isOpen && sheet == null && window.width < 440 + 40 + ArcadeDepth.lg
          ? Padding(
              padding: const EdgeInsets.only(left: ArcadeDepth.lg),
              child: surface,
            )
          : surface,
    );
  }
}

/// A plain paragraph of a dialog. [strong] is a part to show in the strong colour, bold.
class DialogText extends StatelessWidget {
  const DialogText(this.text, {super.key, this.strong});

  /// A bold beginning ("Bulk trash to the curb").
  final String? strong;
  final String text;

  @override
  Widget build(BuildContext context) => ArcadeText.rich(
    TextSpan(
      children: [
        if (strong case final strong?) TextSpan(text: strong, style: context.type.bodyStrong),
        TextSpan(text: text),
      ],
    ),
    style: context.type.bodyDim,
  );
}

/// Opens a dialog over the page. The focus goes to its first control, Tab stays inside, Escape closes it, and the
/// focus goes back to what opened it. A press beside the dialog does nothing.
///
/// [canClose] answers false while a request of the dialog is on its way: Escape then does nothing.
///
/// The dialog also closes when the widget of [context] has left the page, because what it asks about is gone. Open it
/// from the context of that thing: the row, or the form. While [canClose] answers false, it waits.
///
/// Two presses can come before the next frame. The second one opens nothing and is answered null at once.
Future<T?> showArcadeDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool Function()? canClose,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (_isCovered(context, navigator)) return null;
  return navigator.push(
    RawDialogRoute<T>(
      barrierDismissible: false,
      barrierColor: context.colors.surfaceBackdrop,
      transitionDuration: Duration.zero,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      transitionBuilder: (context, animation, secondary, child) => child,
      pageBuilder: (_, animation, secondary) => _DialogFrame(opener: context, canClose: canClose, builder: builder),
    ),
  );
}

/// Whether something stands over the page or the dialog of [context]. The route of [context] cannot say it: the screens
/// of a member have a navigator of their own, and a dialog is in the one above.
bool _isCovered(BuildContext context, NavigatorState navigator) {
  Route<Object?>? top;
  // It stops at the first one, so it closes nothing.
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  // Null before the first frame of the route.
  final content = switch (top) {
    final ModalRoute<Object?> route => route.subtreeContext,
    _ => null,
  };
  var isInside = false;
  context.visitAncestorElements((element) {
    isInside = element == content;
    return !isInside;
  });
  return !isInside;
}

class _DialogFrame extends StatefulWidget {
  const _DialogFrame({required this.opener, required this.builder, this.canClose});

  final BuildContext opener;
  final WidgetBuilder builder;
  final bool Function()? canClose;

  @override
  State<_DialogFrame> createState() => _DialogFrameState();
}

class _DialogFrameState extends State<_DialogFrame> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // On the scope of the dialog, which holds the focus when no control does: after a press beside a text field.
    FocusScope.of(context).onKeyEvent = _onKey;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _close();
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = FocusScope.of(context);
      final focused = scope.focusedChild;
      if (focused == null || focused.children.isNotEmpty && focused.skipTraversal) {
        FocusTraversalGroup.maybeOf(context)?.findFirstFocus(scope, ignoreCurrentFocus: true)?.requestFocus();
      }
      _watchOpener();
    });
  }

  /// Looks after each frame. It asks for no frame itself: a widget only leaves the page in one.
  void _watchOpener() {
    if (!mounted) return;
    if (!widget.opener.mounted && (widget.canClose?.call() ?? true)) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _watchOpener());
  }

  void _close() {
    // A second press can come while it closes: it must not close the screen below.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (widget.canClose?.call() ?? true) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dialog = Builder(builder: widget.builder);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => didPop || OpenLists.closeLast() ? null : _close(),
      child: Padding(
        padding: MediaQuery.viewInsetsOf(context),
        child: SafeArea(
          minimum: const EdgeInsets.all(8),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.lg, bottom: ArcadeDepth.lg),
              child: _OpenDialog(
                // A text field asks for one above it. It draws nothing.
                child: Material(type: MaterialType.transparency, child: dialog),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tells the [ArcadeDialog] below that it is open, and not a sample on the component sheet.
class _OpenDialog extends InheritedWidget {
  const _OpenDialog({required super.child});

  static bool isAbove(BuildContext context) => context.getInheritedWidgetOfExactType<_OpenDialog>() != null;

  @override
  bool updateShouldNotify(_OpenDialog old) => false;
}

/// Asks before something that cannot be undone. The safe key comes first and has the focus.
///
/// [onConfirm] does the work. Both keys are busy while it runs, and one press runs it once. The dialog closes when it
/// ends well. When it throws, the dialog stays and says [errorText].
///
/// Each line of [text] is a paragraph. [strong] begins the first one.
///
/// [confirmLook] is for a change that takes nothing away.
///
/// Answers true when the person confirmed and the work is done.
Future<bool> showConfirmation(
  BuildContext context, {
  required String id,
  required String barLabel,
  required String title,
  required String text,
  String? strong,
  required String keepLabel,
  required String confirmLabel,
  ButtonVariant confirmLook = ButtonVariant.discard,
  required Future<void> Function() onConfirm,
  required String Function(Object error) errorText,
}) async {
  final guard = OnceGuard();
  String? problem;
  final confirmed = await showArcadeDialog<bool>(
    context,
    canClose: () => !guard.busy,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => ListenableBuilder(
        listenable: guard,
        builder: (context, _) => ArcadeDialog(
          id: id,
          barLabel: barLabel,
          title: title,
          actions: [
            ArcadeButton(
              id: '$id.keep',
              label: keepLabel,
              busy: guard.busy,
              onPressed: () => Navigator.of(context).pop(false),
            ),
            ArcadeButton(
              id: '$id.confirm',
              label: confirmLabel,
              variant: confirmLook,
              busy: guard.busy,
              onPressed: () => unawaited(
                guard.run(() async {
                  setState(() => problem = null);
                  try {
                    await onConfirm();
                  } on Object catch (error) {
                    if (context.mounted) setState(() => problem = errorText(error));
                    return;
                  }
                  if (context.mounted) Navigator.of(context).pop(true);
                }),
              ),
            ),
          ],
          note: NoteRegion(
            id: 'dialog.$id',
            gap: 10,
            child: problem == null ? null : Note(problem!, look: NoteLook.field),
          ),
          children: [
            for (final (at, line) in text.split('\n').indexed) DialogText(line, strong: at == 0 ? strong : null),
          ],
        ),
      ),
    ),
  );
  guard.dispose();
  return confirmed ?? false;
}
