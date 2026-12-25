import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/query/query.dart';
import '../../../design/design.dart';

/// Closes the sheet, unless it is already closing: a second press must not close the screen below.
void closeSheet<T extends Object>(BuildContext context, [T? chosen]) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop(chosen);
}

/// What a [PlaceBrowser] shows now.
@immutable
class BrowserLevel {
  const BrowserLevel({
    required this.places,
    required this.chain,
    required this.term,
    required this.height,
    required this.low,
    required this.go,
    required this.focusHere,
  });

  final PlaceTree places;

  /// The path to the level on show, from Home.
  final List<Place> chain;
  Place get here => chain.last;

  /// What is searched, or empty.
  final String term;

  /// The height of all of it, and whether the window is a low one.
  final double height;
  final bool low;

  /// Shows the level of a place, and ends the search.
  final ValueChanged<Place> go;

  /// Gives the focus to the key of the level on show, for a control that goes away.
  final VoidCallback focusHere;
}

/// Going through the places, one level at a time: the path on top, a search to jump, the [list] of that level and a
/// [foot] with the keys. The place choice and the item choice are made of it. It fills the box that it is given.
class PlaceBrowser extends ConsumerStatefulWidget {
  const PlaceBrowser({
    super.key,
    required this.start,
    required this.findLabel,
    this.arrived,
    this.onBrowse,
    required this.cancelKey,
    required this.list,
    required this.foot,
  });

  /// The level that it opens at; Home when that place is not there.
  final String? start;
  final String findLabel;

  /// What a screen reader is told at another level. The path alone when null.
  final String Function(String path)? arrived;

  /// The member went to another level.
  final VoidCallback? onBrowse;

  /// The only key while there are no places.
  final Widget cancelKey;

  /// The rows, or what the search found. Give it a key where another level must start at its top.
  final Widget Function(BuildContext context, BrowserLevel level) list;
  final Widget Function(BuildContext context, BrowserLevel level) foot;

  @override
  ConsumerState<PlaceBrowser> createState() => _PlaceBrowserState();
}

class _PlaceBrowserState extends ConsumerState<PlaceBrowser> {
  final _query = TextEditingController();

  /// The level on show, as the path down to it: if it is deleted elsewhere, the nearest place above it takes over.
  List<String>? _trail;

  /// The focus is to go to the level on show as soon as there is one: as the sheet opens, or once the places are read.
  /// Not `autofocus`: the dialog would give the focus to its first control before that.
  bool _takesFocus = true;

  /// The focus of each key of the path, by its place.
  final _pathNodes = <String, FocusNode>{};

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    for (final node in _pathNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeOf(String id) => _pathNodes.putIfAbsent(id, FocusNode.new);

  /// The path to the level on show.
  List<Place> _chain(PlaceTree places, Place home) {
    final trail = _trail ?? [for (final place in places.pathTo(widget.start ?? home.id)) place.id];
    final here = trail.lastWhere((id) => places.find(id) != null, orElse: () => home.id);
    final chain = places.pathTo(here);
    if (trail.isNotEmpty && trail.last != here && (_pathNodes[trail.last]?.hasFocus ?? false)) _focusOn(here);
    _trail = [for (final place in chain) place.id];
    if (_takesFocus) _focusOn(here);
    _takesFocus = false;
    return chain;
  }

  void _focusOn(String id) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _pathNodes[id]?.requestFocus();
  });

  void _go(PlaceTree places, Place place) {
    final chain = places.pathTo(place.id);
    setState(() => _trail = [for (final step in chain) step.id]);
    _query.clear();
    // The key that was pressed has gone.
    _focusOn(place.id);
    widget.onBrowse?.call();
    final path = pathText(chain.map((step) => step.name));
    announce(widget.arrived?.call(path) ?? path);
  }

  /// Escape empties the search first; the dialog hears the next one.
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape || _query.text.isEmpty) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _query.clear();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(householdPlacesProvider);
    final places = answer.data;
    final home = places?.home;
    return LayoutBuilder(
      builder: (context, box) {
        // The last resort, on a screen too small for a row and the keys: all of it scrolls.
        final height = math.max(box.maxHeight, MediaQuery.textScalerOf(context).scale(300));
        final low = MediaQuery.sizeOf(context).height <= 500;
        return SingleChildScrollView(
          child: SizedBox(
            height: height,
            child: places == null || home == null
                ? _notRead(answer, height, low)
                : _level(places, _chain(places, home), height, low),
          ),
        );
      },
    );
  }

  /// The places are not there yet.
  Widget _notRead(Answer<PlaceTree> answer, double height, bool low) {
    _takesFocus = true;
    final texts = context.l10n;
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: error == null
                ? LoadingLine(texts.placesLoading, id: 'picker')
                : EmptyState(
                    error.words ?? texts.placesLoadFailed,
                    action: ArcadeButton(
                      id: 'picker.retry',
                      label: texts.placesRetry,
                      size: ButtonSize.sm,
                      busy: answer.reading,
                      onPressed: () => ref.read(householdPlacesProvider.notifier).tryAgain(),
                    ),
                  ),
          ),
        ),
        BrowserFoot(maxHeight: height / 2, low: low, keys: [widget.cancelKey]),
      ],
    );
  }

  Widget _level(PlaceTree places, List<Place> chain, double height, bool low) {
    final here = chain.last;
    final level = BrowserLevel(
      places: places,
      chain: chain,
      term: _query.text.trim(),
      height: height,
      low: low,
      go: (place) => _go(places, place),
      focusHere: () => _focusOn(here.id),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Top(
          low: low,
          search: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onKeyEvent: _onSearchKey,
            child: ArcadeTextInput(
              id: 'picker.find',
              label: widget.findLabel,
              hideLabel: true,
              placeholder: widget.findLabel,
              prefix: ArcadeIcons.search,
              controller: _query,
              autocorrect: false,
              // Enter does nothing, and the field keeps the focus.
              textInputAction: TextInputAction.unspecified,
            ),
          ),
          path: level.term.isEmpty
              ? _Path(maxHeight: math.max(48, height * 0.2), chain: chain, nodeOf: _nodeOf, onGo: level.go)
              : null,
        ),
        Expanded(child: widget.list(context, level)),
        widget.foot(context, level),
      ],
    );
  }
}

/// The search, and the path when nothing is searched. It stays in view.
class _Top extends StatelessWidget {
  const _Top({required this.low, required this.search, required this.path});

  final bool low;
  final Widget search;
  final Widget? path;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: Container(
      padding: EdgeInsets.fromLTRB(
        14 - _Path.around,
        low ? 8 : 14,
        14,
        (low ? 6 : 10) - (path == null ? 0 : _Path.below),
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(width: 2, color: context.colors.borderLine)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: _Path.around),
            child: search,
          ),
          if (path case final path?) ...[
            SizedBox(height: (low ? ArcadeSpace.s2 : ArcadeSpace.s3) - _Path.around),
            path,
          ],
        ],
      ),
    ),
  );
}

/// The way from Home to the level on show, as keys that go back up. A long one scrolls and shows its end first.
class _Path extends StatelessWidget {
  const _Path({required this.maxHeight, required this.chain, required this.nodeOf, required this.onGo});

  /// The room for the slab and the focus ring of its keys, which it cuts at its edges: above and at the left, and below.
  /// It stands that much closer to what is around it, so that the keys do not move.
  static const double around = 4;
  static const double below = ArcadeDepth.sm + 2;

  final double maxHeight;
  final List<Place> chain;
  final FocusNode Function(String id) nodeOf;
  final ValueChanged<Place> onGo;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.picker.path',
      role: SemanticsRole.navigation,
      label: context.l10n.placesPathLabel,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(around, around, ArcadeDepth.sm, below),
          child: Wrap(
            spacing: 6,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (index, place) in chain.indexed)
                Row(
                  key: ValueKey(place.id),
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    if (index > 0)
                      ExcludeSemantics(
                        child: ArcadeText('›', style: context.type.body.copyWith(color: colors.textFaint)),
                      ),
                    Flexible(
                      child: BrowserKey(
                        id: 'picker.path.${place.id}',
                        label: place.name,
                        lit: place.id == chain.last.id,
                        small: true,
                        focusNode: nodeOf(place.id),
                        onPressed: () => onGo(place),
                        builder: (color) => ArcadeText(
                          place.name,
                          style: context.type.display(12, height: 1.3, spacing: 0.03, color: color),
                          textAlign: TextAlign.center,
                          centred: true,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rows of a level, or what answers the search. A household can have 2,000 places: only the rows on show are built.
class BrowserRows extends StatelessWidget {
  const BrowserRows({super.key, required this.low, required this.count, required this.row, this.after = const []});

  final bool low;
  final int count;

  /// A row. Its key is the one of what it shows.
  final Widget Function(BuildContext context, int index) row;

  /// Under the rows, or in their place: a [NoRows], a line, a key.
  final List<Widget> after;

  @override
  Widget build(BuildContext context) {
    final edge = low ? ArcadeSpace.s2 : 14.0;
    return FocusTraversalGroup(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, edge, 18, edge),
            sliver: SliverMainAxisGroup(
              slivers: [
                if (count > 0)
                  SliverSemantics(
                    container: true,
                    explicitChildNodes: true,
                    role: SemanticsRole.list,
                    sliver: SliverList.separated(
                      // An index would put a node between the list and its rows.
                      addSemanticIndexes: false,
                      itemCount: count,
                      separatorBuilder: (context, index) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final child = row(context, index);
                        return Semantics(
                          key: child.key,
                          container: true,
                          explicitChildNodes: true,
                          role: SemanticsRole.listItem,
                          child: child,
                        );
                      },
                    ),
                  ),
                if (after.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.only(top: count > 0 ? 14 : 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: after),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The line for no rows.
class NoRows extends StatelessWidget {
  const NoRows(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Face(
    look: FaceLook(face: context.colors.none, edge: context.colors.borderKey, dashed: true),
    padding: const EdgeInsets.all(ArcadeSpace.s3),
    child: SizedBox(
      width: double.infinity,
      child: ArcadeText(words, style: context.type.bodyDim, textAlign: TextAlign.center),
    ),
  );
}

/// A place in the list: its name, a line under it, and the sign that leads down.
class PlaceKeyRow extends StatelessWidget {
  const PlaceKeyRow(this.place, {super.key, this.sub, required this.goesDown, required this.onPressed});

  final Place place;
  final String? sub;

  /// It leads to the level below, and shows it.
  final bool goesDown;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => BrowserKey(
    id: 'picker.place.${place.id}',
    label: [place.name, ?sub].join(', '),
    onPressed: onPressed,
    builder: (color) => Row(
      spacing: ArcadeSpace.s2,
      children: [
        Expanded(
          child: KeyWords(place.name, sub: sub, color: color),
        ),
        if (goesDown)
          ArcadeText('›', style: context.type.text(24, height: 1, bold: true, color: context.colors.stateLit)),
      ],
    ),
  );
}

/// The name on a row, and the line under it.
class KeyWords extends StatelessWidget {
  const KeyWords(this.name, {super.key, this.sub, required this.color});

  final String name;
  final String? sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    // The one of a key with letters of 16px.
    const spacing = 16 * 0.03;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArcadeText(
          name,
          style: type.text(16, height: 1.25, bold: true, color: color).copyWith(letterSpacing: spacing),
        ),
        if (sub case final sub?)
          ArcadeText(
            sub,
            style: type.text(14, height: 1.25, color: context.colors.textDim).copyWith(letterSpacing: spacing),
          ),
      ],
    );
  }
}

/// A raised key with a place or an item on it: a small one of the path, or a row of the list. It has the look of a quiet
/// [ArcadeButton]; the level on show has a lit edge.
class BrowserKey extends StatelessWidget {
  const BrowserKey({
    super.key,
    required this.id,
    required this.label,
    required this.onPressed,
    required this.builder,
    this.lit = false,
    this.small = false,
    this.focusNode,
  });

  final String id;
  final String label;

  /// Null: it cannot be chosen. It lies flat.
  final VoidCallback? onPressed;
  final Widget Function(Color color) builder;
  final bool lit;
  final bool small;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final depth = small ? ArcadeDepth.sm : ArcadeDepth.md;
    return Pressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'button.$id',
        label: label,
        button: true,
        enabled: onPressed != null,
        selected: lit ? true : null,
        onTap: onTap,
      ),
      builder: (context, state) {
        final off = onPressed == null;
        final (shift, shadows) = off
            ? (Offset(depth, depth), const <CssShadow>[])
            : state.pressed
            ? (
                Offset(depth, depth),
                [CssShadow(Offset.zero, colors.none, inset: true), CssShadow.slab(0, colors.keySlab)],
              )
            : state.hovered
            ? (
                const Offset(-1, -1),
                [CssShadow.bevel(colors.keyBevelStrong), CssShadow.slab(depth + 1, colors.keySlab)],
              )
            : (Offset.zero, [CssShadow.bevel(colors.keyBevelStrong), CssShadow.slab(depth, colors.keySlab)]);
        return Face(
          look: FaceLook(
            face: off ? colors.surfaceCard : colors.surfaceKey,
            edge: off
                ? colors.borderLine
                : lit
                ? colors.stateLit
                : colors.borderKey,
            shift: shift,
            shadows: shadows,
          ),
          ringed: state.focused,
          minHeight: small ? 34 : 48,
          padding: small
              ? const EdgeInsets.symmetric(horizontal: 12)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Align(
            alignment: small ? Alignment.center : Alignment.centerLeft,
            widthFactor: small ? 1 : null,
            heightFactor: 1,
            child: builder(
              off
                  ? colors.textDim
                  : lit
                  ? colors.stateLit
                  : colors.textStrong,
            ),
          ),
        );
      },
    );
  }
}

/// What is chosen, why it cannot be, and the keys. Its texts are cut between whole lines and scroll, so that the keys
/// stay in view.
class BrowserFoot extends StatelessWidget {
  const BrowserFoot({
    super.key,
    required this.maxHeight,
    required this.low,
    this.chosen,
    this.note,
    required this.keys,
  });

  final double maxHeight;
  final bool low;

  /// The path that the confirm key chooses.
  final String? chosen;
  final String? note;
  final List<Widget> keys;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final small = type.text(14, height: 1.4, color: context.colors.textDim);
    final line = MediaQuery.textScalerOf(context).scale(14) * 1.4;
    final window = MediaQuery.sizeOf(context).height;

    /// A share of the window's height in whole lines, [least] at least.
    double lines(double share, int least) => math.max(least, (window * share / line).floor()) * line;

    return FocusTraversalGroup(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(width: 2, color: context.colors.borderLine)),
          ),
          child: SingleChildScrollView(
            reverse: true,
            padding: low ? const EdgeInsets.fromLTRB(14, 8, 18, 8) : const EdgeInsets.fromLTRB(14, 12, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (chosen case final chosen?)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: lines(0.08, 1)),
                    child: SingleChildScrollView(
                      child: ArcadeText.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${context.l10n.pickerChosen} '),
                            TextSpan(text: chosen, style: type.text(14, height: 1.4, bold: true)),
                          ],
                        ),
                        style: small,
                      ),
                    ),
                  ),
                const SizedBox(height: ArcadeSpace.s2),
                NoteRegion(
                  id: 'picker',
                  child: note == null
                      ? null
                      : ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: lines(0.2, 2) + 12),
                          child: SingleChildScrollView(child: Note(note!, look: NoteLook.line)),
                        ),
                ),
                const SizedBox(height: ArcadeSpace.s2),
                Wrap(alignment: WrapAlignment.end, spacing: 14, runSpacing: 14, children: keys),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
