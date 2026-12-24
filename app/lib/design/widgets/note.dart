import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/flex_wrap.dart';
import '../theme.dart';
import '../tokens.dart';
import 'button.dart';

enum NoteLook {
  /// At the top of a page or over a form.
  page,

  /// Under a field or a list: less room around the words.
  field,

  /// An aside with a title, dashed, with a yellow bar.
  aside,

  /// A small line at the foot of a dialog: a bar and no frame.
  line,
}

/// A plain line: information, never an alarm. All the notes and banners of the app are one of these looks.
///
/// Put it in a [NoteRegion] when it comes and goes, so that a screen reader hears it.
class Note extends StatelessWidget {
  const Note(String this.text, {super.key, this.look = NoteLook.page, this.title, this.action, this.compact = false})
    : span = null;

  /// A note with a link in its words: see `TextLink.span`.
  const Note.rich(InlineSpan this.span, {super.key, this.look = NoteLook.page, this.title, this.action})
    : text = null,
      compact = false;

  final String? text;
  final InlineSpan? span;
  final NoteLook look;

  /// A bold first line.
  final String? title;

  /// A key under the words ("Dismiss", "Try again").
  final Widget? action;

  /// An aside with less room, for a form that must fit on the first screen. On a phone its words are small too.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final style = look == NoteLook.line
        ? type.text(14, height: 1.4)
        : compact && !context.isWide
        ? type.small
        : type.body;
    return _NoteFrame(
      look: look,
      compact: compact,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: look != NoteLook.aside
            ? 0
            : compact
            ? 2
            : ArcadeSpace.s1,
        children: [
          if (title case final title?) ArcadeText(title, style: type.bodyStrong),
          ArcadeText.rich(
            span ?? TextSpan(text: text),
            style: style.copyWith(color: colors.textStrong),
          ),
          if (action case final action?)
            Padding(
              padding: const EdgeInsets.only(top: ArcadeSpace.s2, right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
              child: action,
            ),
        ],
      ),
    );
  }
}

class _NoteFrame extends StatelessWidget {
  const _NoteFrame({required this.look, this.compact = false, required this.child});

  final NoteLook look;
  final bool compact;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final edge = look == NoteLook.line ? 0.0 : 2.0;
    final padding = switch (look) {
      NoteLook.aside when compact => const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      NoteLook.page || NoteLook.aside => const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      NoteLook.field => const EdgeInsets.symmetric(horizontal: ArcadeSpace.s3, vertical: ArcadeSpace.s2),
      NoteLook.line => const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    };
    return CustomPaint(
      painter: _NotePainter(
        face: look == NoteLook.aside ? colors.surfaceCard : colors.surfaceWell,
        edge: colors.borderKey,
        bar: look == NoteLook.aside ? colors.labelAccent : colors.stateLit,
        edgeWidth: edge,
        dashed: look == NoteLook.aside,
      ),
      child: Container(
        width: double.infinity,
        padding: padding + EdgeInsets.fromLTRB(6, edge, edge, edge),
        child: child,
      ),
    );
  }
}

/// A frame of 2px with a bar of 6px on the left. The two meet on the diagonal, as a browser joins two borders.
class _NotePainter extends CustomPainter {
  const _NotePainter({
    required this.face,
    required this.edge,
    required this.bar,
    required this.edgeWidth,
    required this.dashed,
  });

  final Color face;
  final Color edge;
  final Color bar;
  final double edgeWidth;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final outer = RRect.fromRectAndRadius(box, Radius.circular(edgeWidth == 0 ? 0 : ArcadeRadius.sm));
    canvas
      ..save()
      ..clipRRect(outer)
      ..drawRect(box, Paint()..color = face);
    if (edgeWidth > 0) {
      if (dashed) {
        paintDashedSides(canvas, box, edge, edgeWidth);
      } else {
        canvas.drawDRRect(
          RRect.fromRectAndRadius(box, Radius.zero),
          RRect.fromRectAndRadius(box.deflate(edgeWidth), Radius.zero),
          Paint()..color = edge,
        );
      }
    }
    final barPath = Path()
      ..addPolygon([box.topLeft, Offset(6, edgeWidth), Offset(6, size.height - edgeWidth), box.bottomLeft], true);
    if (edgeWidth > 0) canvas.drawPath(barPath, Paint()..color = face);
    canvas
      ..drawPath(barPath, Paint()..color = bar)
      ..restore();
  }

  @override
  bool shouldRepaint(_NotePainter old) => old.face != face || old.bar != bar || old.edge != edge;
}

/// Where a note appears. It is always in the page, empty at first, so that a screen reader is already listening when
/// it fills. Empty, it takes no room; with a note, it takes the whole width.
class NoteRegion extends StatefulWidget {
  const NoteRegion({super.key, required this.id, this.alert = false, this.gap = 0, this.child});

  /// Its name for tests: `note.<id>`.
  final String id;

  /// Read at once, over what is being read: only for the refusals of the screens before sign-in.
  final bool alert;

  /// The room above the note. An empty region takes none: do not put it in a column with a spacing of its own.
  final double gap;

  /// A child with another key is a new note, which a screen reader hears even when it says the same.
  final Widget? child;

  @override
  State<NoteRegion> createState() => _NoteRegionState();
}

class _NoteRegionState extends State<NoteRegion> {
  static int _made = 0;

  /// Regions side by side are read in the order in which they were made. Empty, they stand in one place, and Flutter
  /// would order them anew when one fills: the browser then takes it out of the page and puts it back, and a screen
  /// reader can miss its first note.
  final _order = OrdinalSortKey((_made++).toDouble(), name: 'note');

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    return Align(
      // Flutter leaves a node without a size out of the semantics tree. An empty region is a sliver there, and nothing in
      // the layout. It is thin enough to overlap neither what stands above nor what stands below, for the reading order.
      alignment: Alignment.centerLeft,
      widthFactor: child == null ? 0 : null,
      heightFactor: child == null ? 0 : 1,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        identifier: 'note.${widget.id}',
        sortKey: _order,
        // A browser announces the change of a status or an alert by itself. A phone needs the live region.
        role: widget.alert ? SemanticsRole.alert : SemanticsRole.status,
        child: child == null
            ? const SizedBox(width: 1, height: 0.25)
            : Padding(
                padding: EdgeInsets.only(top: widget.gap),
                child: Semantics(
                  // A child with another key is a new note.
                  key: child.key == null ? null : ValueKey((NoteRegion, child.key)),
                  liveRegion: !kIsWeb,
                  container: true,
                  child: child,
                ),
              ),
      ),
    );
  }
}

/// "A new version is ready." with a Refresh key. Calm information: nothing closes it and nothing reloads by itself, so
/// nothing being typed is lost. One press, one reload.
class NewVersionNote extends StatefulWidget {
  const NewVersionNote({super.key, required this.text, required this.refreshLabel, required this.onRefresh});

  final String text;
  final String refreshLabel;
  final VoidCallback onRefresh;

  @override
  State<NewVersionNote> createState() => _NewVersionNoteState();
}

class _NewVersionNoteState extends State<NewVersionNote> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => _NoteFrame(
    look: NoteLook.page,
    child: FlexWrap(
      columnGap: 14,
      rowGap: 10,
      children: [
        FlexItem(basis: 192, grow: true, child: ArcadeText(widget.text, style: context.type.bodyStrong)),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
          child: ArcadeButton(
            id: 'refresh',
            label: widget.refreshLabel,
            variant: ButtonVariant.secondary,
            size: ButtonSize.sm,
            onPressed: () {
              if (_pressed) return;
              _pressed = true;
              widget.onRefresh();
            },
          ),
        ),
      ],
    ),
  );
}
