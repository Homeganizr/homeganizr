import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/format/search.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/report_error.dart';
import '../../../design/design.dart';
import 'place_browser.dart';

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
        if (context.mounted) closeSheet(context);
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
    if (to.id == widget.current?.call()) return closeSheet(context);
    final send = widget.send;
    if (send == null) return closeSheet(context, to);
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
      if (problem == null) return closeSheet(context, to);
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
        onCancel: () => closeSheet(context),
        onConfirm: (to) => unawaited(_confirm(to)),
      ),
    ),
  );
}

/// Choosing a place, one level at a time. It fills the box that it is given. [showPlacePicker] opens it in a sheet, which
/// is what a screen needs.
class PlacePicker extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final cancel = ArcadeButton(
      id: 'picker.cancel',
      label: context.l10n.placesCancelKey,
      busy: busy,
      onPressed: onCancel,
    );
    return PlaceBrowser(
      start: start,
      findLabel: context.l10n.pickerFind,
      arrived: (path) => context.l10n.pickerChosenSaid(path: path),
      onBrowse: onBrowse,
      cancelKey: cancel,
      list: _list,
      foot: (context, level) => _foot(context, level, cancel),
    );
  }

  Widget _list(BuildContext context, BrowserLevel level) {
    final texts = context.l10n;
    final BrowserLevel(:places, :here, :term) = level;
    final found = term.isEmpty
        ? places.childrenOf(here.id)
        : [
            for (final place in places.all)
              if (matches(place.name, term)) place,
          ];
    return BrowserRows(
      // Another level starts at its top.
      key: ValueKey((here.id, term)),
      low: level.low,
      count: found.length,
      row: (context, index) {
        final place = found[index];
        return PlaceKeyRow(
          place,
          key: ValueKey(place.id),
          sub: term.isEmpty ? keyNote?.call(place) : pathText(places.pathTo(place.id).map((step) => step.name)),
          goesDown: term.isEmpty,
          onPressed: () => level.go(place),
        );
      },
      after: [if (found.isEmpty) NoRows(term.isEmpty ? texts.pickerNoneInside(name: here.name) : texts.pickerNoMatch)],
    );
  }

  Widget _foot(BuildContext context, BrowserLevel level, Widget cancel) {
    final BrowserLevel(:here, :chain) = level;
    final refused = refusal?.call(here, chain);
    return BrowserFoot(
      maxHeight: level.height / 2,
      low: level.low,
      chosen: pathText(chain.map((place) => place.name)),
      note: refused ?? problem,
      keys: [
        cancel,
        ArcadeButton(
          id: 'picker.confirm',
          label: confirmLabel(here),
          variant: ButtonVariant.primary,
          // Refused, it is off but keeps the focus.
          busy: busy || refused != null,
          onPressed: () => onConfirm(here),
        ),
      ],
    );
  }
}
