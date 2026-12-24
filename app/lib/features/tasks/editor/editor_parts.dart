import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../design/design.dart';
import '../sticky.dart';

/// Parts under each other, with the room of the form between them.
class FormStack extends StatelessWidget {
  const FormStack({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 18,
    children: children,
  );
}

/// A part of a panel under a dashed rule.
class Ruled extends StatelessWidget {
  const Ruled({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [const DashedRule(), const SizedBox(height: 18), child],
  );
}

/// Words and controls that read as one line: "Every 2 weeks after it's done". [label] names the group.
class RuleLine extends StatelessWidget {
  const RuleLine({super.key, this.label, this.spacing = 10, required this.children});

  final String? label;
  final double spacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final line = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: spacing,
      runSpacing: 12,
      children: children,
    );
    return label == null ? line : Semantics(container: true, explicitChildNodes: true, label: label, child: line);
  }
}

/// The note at a control that has none of its own.
class FieldNote extends StatelessWidget {
  const FieldNote(this.id, this.words, {super.key});

  final String id;
  final String? words;

  @override
  Widget build(BuildContext context) => NoteRegion(
    id: 'field.$id',
    gap: 6,
    child: words == null ? null : Note(words!, look: NoteLook.field),
  );
}

/// Gives the focus that [node] is asked to take to the first control inside: the chosen key of a group.
class FocusInside extends StatefulWidget {
  const FocusInside({super.key, required this.node, required this.child});

  final FocusNode node;
  final Widget child;

  @override
  State<FocusInside> createState() => _FocusInsideState();
}

class _FocusInsideState extends State<FocusInside> {
  @override
  void initState() {
    super.initState();
    widget.node.addListener(_pass);
  }

  @override
  void dispose() {
    widget.node.removeListener(_pass);
    super.dispose();
  }

  void _pass() {
    if (widget.node.hasPrimaryFocus) widget.node.traversalDescendants.firstOrNull?.requestFocus();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: widget.node, skipTraversal: true, includeSemantics: false, child: widget.child);
}

/// Enter on a switch or a choice sends the form, as in a browser. A text field tells the form itself, and in the notes
/// Enter is a new line.
class EnterSends extends StatelessWidget {
  const EnterSends({super.key, required this.onEnter, required this.child});

  final VoidCallback onEnter;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: (_, event) {
      final isEnter =
          event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
      final focused = FocusManager.instance.primaryFocus?.context;
      if (!isEnter || focused?.findAncestorWidgetOfExactType<EditableText>() != null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) onEnter();
      return KeyEventResult.handled;
    },
    child: child,
  );
}

/// The form and, on a computer, the column beside it, which stays in view while the form scrolls. On a phone the column
/// comes last.
class BesideForm extends StatefulWidget {
  const BesideForm({super.key, required this.form, required this.side});

  final Widget form;
  final Widget side;

  @override
  State<BesideForm> createState() => _BesideFormState();
}

class _BesideFormState extends State<BesideForm> {
  final _formKey = GlobalKey();
  final _sideKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final form = KeyedSubtree(key: _formKey, child: widget.form);
    final side = KeyedSubtree(key: _sideKey, child: widget.side);
    if (!context.isComputer) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 18, children: [form, side]);
    }
    // The Tab key and a reader go through the whole form first: by their places, the keys of the column would come
    // between the panels.
    Widget whole(double order, Widget child) => FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: FocusTraversalGroup(
        child: Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child),
      ),
    );
    return StickyArea(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 40,
          children: [
            Expanded(child: whole(0, form)),
            Sticky(top: 44, child: SizedBox(width: 340, child: whole(1, side))),
          ],
        ),
      ),
    );
  }
}
