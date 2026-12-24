import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/format/search.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/query/query.dart';
import '../../../core/report_error.dart';
import '../../../design/design.dart';

/// Opens the place choice in a tall sheet, at the place [start], or at Home when that place is not there. Answers the
/// chosen place, or null when nothing was chosen. The focus goes back to what opened it.
///
/// * [confirmLabel] gives the words of the confirm key for the place on show.
/// * [refusal] says why the place on show cannot be chosen: the key is then off. [chain] is the path to it, from Home.
///   It is asked again at each change of the places, so read them inside it.
/// * [keyNote] is a line under the name of a place in the list, for one that cannot be chosen.
/// * [send] makes the change on the server. It answers null when that is done, or why the server refused: the sheet
///   then stays open and shows those words. The keys are busy meanwhile, and one press sends once. Without it, the sheet
///   closes at once with the choice.
/// * [current] says where the thing is now. Choosing that place closes the sheet with null and sends nothing.
///
/// To move a place, call [showPlaceMove].
Future<Place?> showPlacePicker(
  BuildContext context, {
  required String title,
  required String? start,
  required String Function(Place here) confirmLabel,
  String? Function(Place here, List<Place> chain)? refusal,
  String? Function(Place place)? keyNote,
  Future<String?> Function(Place to)? send,
  String? Function()? current,
}) => _open(
  context,
  (guard) => _PickerSheet(
    guard: guard,
    title: title,
    start: start,
    confirmLabel: confirmLabel,
    refusal: refusal,
    keyNote: keyNote,
    send: send,
    current: current,
  ),
);

/// Opens the place choice to move the place [placeId], at the place that holds it now. It refuses by itself what cannot
/// be: into itself, too deep, a name already there. It closes when the place is deleted elsewhere. Not for Home.
///
/// [send] is that of [showPlacePicker]. Answers the new parent, or null when nothing moved.
Future<Place?> showPlaceMove(
  BuildContext context, {
  required String placeId,
  required Future<String?> Function(Place to) send,
}) => _open(context, (guard) => _MoveSheet(guard: guard, placeId: placeId, send: send));

Future<Place?> _open(BuildContext context, Widget Function(OnceGuard guard) sheet) async {
  final guard = OnceGuard();
  final chosen = await showArcadeDialog<Place>(
    context,
    canClose: () => !guard.busy,
    builder: (context) => sheet(guard),
  );
  guard.dispose();
  return chosen;
}

/// The sheet of a place that moves: the rules of a move, on the places as they are now.
class _MoveSheet extends ConsumerWidget {
  const _MoveSheet({required this.guard, required this.placeId, required this.send});

  final OnceGuard guard;
  final String placeId;
  final Future<String?> Function(Place to) send;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final places = ref.watch(householdPlacesProvider).data;
    final moved = places?.find(placeId);
    if (places != null && moved == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) _closeSheet(context);
      });
    }
    bool isInsideMoved(Iterable<Place> chain) => chain.any((step) => step.id == placeId);
    return _PickerSheet(
      guard: guard,
      title: moved == null ? texts.pickerChooseTitle : texts.pickerMoveTitle(name: moved.name),
      start: moved?.parentId,
      confirmLabel: (_) => texts.pickerMoveHere,
      refusal: (here, chain) {
        if (places == null || moved == null) return null;
        if (isInsideMoved(chain)) return texts.pickerInsideItself;
        if (chain.length + places.heightOf(placeId) > pathLimit) return texts.placesNoteTooDeep;
        final taken = places.childrenOf(here.id).any((it) => it.id != placeId && sameName(it.name, moved.name));
        return taken ? texts.pickerNameTaken(parent: here.name, name: moved.name) : null;
      },
      keyNote: (place) => places != null && isInsideMoved(places.pathTo(place.id)) ? texts.pickerCannotMoveHere : null,
      send: send,
      current: () => moved?.parentId,
    );
  }
}

/// Closes the sheet, unless it is already closing: a second press must not close the screen below.
void _closeSheet(BuildContext context, [Place? chosen]) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop(chosen);
}

/// The dialog around the picker, and the request of its confirm key.
class _PickerSheet extends StatefulWidget {
  const _PickerSheet({
    required this.guard,
    required this.title,
    required this.start,
    required this.confirmLabel,
    this.refusal,
    this.keyNote,
    this.send,
    this.current,
  });

  final OnceGuard guard;
  final String title;
  final String? start;
  final String Function(Place here) confirmLabel;
  final String? Function(Place here, List<Place> chain)? refusal;
  final String? Function(Place place)? keyNote;
  final Future<String?> Function(Place to)? send;
  final String? Function()? current;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String? _problem;

  Future<void> _confirm(Place to) async {
    if (widget.guard.busy) return;
    if (to.id == widget.current?.call()) return _closeSheet(context);
    final send = widget.send;
    if (send == null) return _closeSheet(context, to);
    await widget.guard.run(() async {
      setState(() => _problem = null);
      String? problem;
      try {
        problem = await send(to);
      } on Object catch (error) {
        reportError(error, 'place picker');
        if (mounted) problem = context.l10n.placesNoteFailed;
      }
      if (!mounted) return;
      if (problem == null) return _closeSheet(context, to);
      setState(() => _problem = problem);
    });
  }

  @override
  Widget build(BuildContext context) => ArcadeDialog.sheet(
    id: 'picker',
    title: widget.title,
    sheet: ListenableBuilder(
      listenable: widget.guard,
      builder: (context, _) => PlacePicker(
        start: widget.start,
        confirmLabel: widget.confirmLabel,
        refusal: widget.refusal,
        keyNote: widget.keyNote,
        busy: widget.guard.busy,
        problem: _problem,
        onBrowse: () => setState(() => _problem = null),
        onCancel: () => _closeSheet(context),
        onConfirm: (to) => unawaited(_confirm(to)),
      ),
    ),
  );
}

/// Choosing a place, one level at a time: the path on top, the places of that level, a search to jump. It fills the box
/// that it is given. [showPlacePicker] opens it in a sheet, which is what a screen needs.
class PlacePicker extends ConsumerStatefulWidget {
  const PlacePicker({
    super.key,
    required this.start,
    required this.confirmLabel,
    this.refusal,
    this.keyNote,
    this.busy = false,
    this.problem,
    this.onBrowse,
    required this.onCancel,
    required this.onConfirm,
  });

  /// The level that it opens at; Home when that place is not there.
  final String? start;

  /// The words of the confirm key for the place on show.
  final String Function(Place here) confirmLabel;

  /// Why the place on show cannot be chosen: the confirm key is then off, and the words are shown.
  final String? Function(Place here, List<Place> chain)? refusal;

  /// A line under the name of a place in the list, for one that cannot be chosen.
  final String? Function(Place place)? keyNote;

  /// A request is on its way: the keys show it.
  final bool busy;

  /// Why the server refused the last choice.
  final String? problem;

  /// The member went to another level: what was said about the last choice goes.
  final VoidCallback? onBrowse;
  final VoidCallback onCancel;
  final ValueChanged<Place> onConfirm;

  @override
  ConsumerState<PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends ConsumerState<PlacePicker> {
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
    announce(context.l10n.pickerChosenSaid(path: pathText(chain.map((step) => step.name))));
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
        _Foot(maxHeight: height / 2, low: low, keys: [_cancelKey]),
      ],
    );
  }

  Widget _level(PlaceTree places, List<Place> chain, double height, bool low) {
    final texts = context.l10n;
    final here = chain.last;
    final term = _query.text.trim();
    final found = term.isEmpty
        ? places.childrenOf(here.id)
        : [
            for (final place in places.all)
              if (matches(place.name, term)) place,
          ];
    final refused = widget.refusal?.call(here, chain);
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
              label: texts.pickerFind,
              hideLabel: true,
              placeholder: texts.pickerFind,
              prefix: ArcadeIcons.search,
              controller: _query,
              autocorrect: false,
              // Enter does nothing, and the field keeps the focus.
              textInputAction: TextInputAction.unspecified,
            ),
          ),
          path: term.isEmpty
              ? _Path(
                  maxHeight: math.max(48, height * 0.2),
                  chain: chain,
                  nodeOf: _nodeOf,
                  onGo: (place) => _go(places, place),
                )
              : null,
        ),
        Expanded(
          child: _Places(
            // Another level starts at its top.
            key: ValueKey((here.id, term)),
            places: found,
            low: low,
            subOf: (place) =>
                term.isEmpty ? widget.keyNote?.call(place) : pathText(places.pathTo(place.id).map((step) => step.name)),
            goesDown: term.isEmpty,
            none: term.isEmpty ? texts.pickerNoneInside(name: here.name) : texts.pickerNoMatch,
            onGo: (place) => _go(places, place),
          ),
        ),
        _Foot(
          maxHeight: height / 2,
          low: low,
          chosen: pathText(chain.map((place) => place.name)),
          note: refused ?? widget.problem,
          keys: [
            _cancelKey,
            ArcadeButton(
              id: 'picker.confirm',
              label: widget.confirmLabel(here),
              variant: ButtonVariant.primary,
              // Refused, it is off but keeps the focus.
              busy: widget.busy || refused != null,
              onPressed: () => widget.onConfirm(here),
            ),
          ],
        ),
      ],
    );
  }

  Widget get _cancelKey => ArcadeButton(
    id: 'picker.cancel',
    label: context.l10n.placesCancelKey,
    busy: widget.busy,
    onPressed: widget.onCancel,
  );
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
                      child: _PlaceKey(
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

/// The places of a level, or those that answer the search. A household can have 2,000: only the rows on show are built.
class _Places extends StatelessWidget {
  const _Places({
    super.key,
    required this.places,
    required this.low,
    required this.subOf,
    required this.goesDown,
    required this.none,
    required this.onGo,
  });

  final List<Place> places;
  final bool low;

  /// The line under a name.
  final String? Function(Place place) subOf;

  /// The rows lead to the level below, and show it.
  final bool goesDown;

  /// The line for no places.
  final String none;
  final ValueChanged<Place> onGo;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final colors = context.colors;
    final edge = low ? ArcadeSpace.s2 : 14.0;
    if (places.isEmpty) {
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(14, edge, 18, edge),
        child: Face(
          look: FaceLook(face: colors.none, edge: colors.borderKey, dashed: true),
          padding: const EdgeInsets.all(ArcadeSpace.s3),
          child: SizedBox(
            width: double.infinity,
            child: ArcadeText(none, style: type.bodyDim, textAlign: TextAlign.center),
          ),
        ),
      );
    }
    return FocusTraversalGroup(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, edge, 18, edge),
            sliver: SliverSemantics(
              container: true,
              explicitChildNodes: true,
              role: SemanticsRole.list,
              sliver: SliverList.separated(
                // An index would put a node between the list and its rows.
                addSemanticIndexes: false,
                itemCount: places.length,
                separatorBuilder: (context, index) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _row(context, places[index]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Place place) {
    final type = context.type;
    final sub = subOf(place);
    // The one of a key with letters of 16px.
    const spacing = 16 * 0.03;
    return Semantics(
      key: ValueKey(place.id),
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.listItem,
      child: _PlaceKey(
        id: 'picker.place.${place.id}',
        label: sub == null ? place.name : '${place.name}, $sub',
        onPressed: () => onGo(place),
        builder: (color) => Row(
          spacing: ArcadeSpace.s2,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ArcadeText(
                    place.name,
                    style: type.text(16, height: 1.25, bold: true, color: color).copyWith(letterSpacing: spacing),
                  ),
                  if (sub != null)
                    ArcadeText(
                      sub,
                      style: type
                          .text(14, height: 1.25, color: context.colors.textDim)
                          .copyWith(letterSpacing: spacing),
                    ),
                ],
              ),
            ),
            if (goesDown) ArcadeText('›', style: type.text(24, height: 1, bold: true, color: context.colors.stateLit)),
          ],
        ),
      ),
    );
  }
}

/// A raised key with a place on it: a small one of the path, or a row of the list. It has the look of a quiet
/// [ArcadeButton]; the level on show has a lit edge.
class _PlaceKey extends StatelessWidget {
  const _PlaceKey({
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
  final VoidCallback onPressed;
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
        enabled: true,
        selected: lit ? true : null,
        onTap: onTap,
      ),
      builder: (context, state) {
        final (shift, shadows) = state.pressed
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
            face: colors.surfaceKey,
            edge: lit ? colors.stateLit : colors.borderKey,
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
            child: builder(lit ? colors.stateLit : colors.textStrong),
          ),
        );
      },
    );
  }
}

/// What is chosen, why it cannot be, and the keys. Its texts are cut between whole lines and scroll, so that the keys
/// stay in view.
class _Foot extends StatelessWidget {
  const _Foot({required this.maxHeight, required this.low, this.chosen, this.note, required this.keys});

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
