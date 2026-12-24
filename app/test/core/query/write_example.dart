// The examples of "How a write and a form are built" in app/README.md. write_example_test.dart runs them.
// In a feature, `@riverpod` makes the providers and the texts come from `context.l10n`.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/form/form_problem.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/query/confirm_write.dart';
import 'package:homeganizr/core/query/paged_query.dart';
import 'package:homeganizr/core/query/write.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

// 1. A write.

final placeWritesProvider = Provider(PlaceWrites.new);

class PlaceWrites {
  PlaceWrites(this._ref);
  final Ref _ref;

  Future<Outcome<Place>> rename(String id, String name) => write(
    _ref,
    (api) => api.places.renamePlace(
      placeId: id,
      body: RenamePlaceRequest(name: PlaceName(name)),
    ),
    after: (_) => _reread(),
    shown: [_ref.read(placeChangesProvider.notifier).lay(id, (tree) => renamed(tree, id, name))],
  );

  Future<Outcome<Place>> move(String id, String parentId) => write(
    _ref,
    (api) => api.places.movePlace(
      placeId: id,
      body: MovePlaceRequest(parentId: parentId),
    ),
    after: (_) => _reread(),
  );

  Future<Outcome<void>> delete(String id) =>
      writeDelete(_ref, (api) => api.places.deletePlace(placeId: id), after: _reread);

  void _reread() => _ref.read(householdPlacesProvider.notifier).reread();
}

// 2. A change shown before the answer.

PlaceTree renamed(PlaceTree tree, String id, String name) =>
    PlaceTree([for (final place in tree.all) place.id == id ? place.copyWith(name: name) : place]);

final placeChangesProvider = NotifierProvider<PlaceChanges, List<LaidChange<PlaceTree>>>(PlaceChanges.new);

class PlaceChanges extends Notifier<List<LaidChange<PlaceTree>>> with Changes<PlaceTree> {
  @override
  List<LaidChange<PlaceTree>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}

// 3. A form, 4. and a dialog that sends.

enum _Field { name }

class PlaceForm extends ConsumerStatefulWidget {
  const PlaceForm({super.key, required this.place, required this.onSaved, required this.onDeleted});
  final Place place;
  final VoidCallback onSaved;
  final VoidCallback onDeleted;

  @override
  ConsumerState<PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends ConsumerState<PlaceForm> {
  late final _name = TextEditingController(text: widget.place.name);
  final _problem = FormProblem(_Field.values);
  final _saving = OnceGuard();

  @override
  void dispose() {
    _name.dispose();
    _problem.dispose();
    _saving.dispose();
    super.dispose();
  }

  _Field? _fieldOf(Refused<Object?> refused) => switch (refused.code) {
    'invalid_name' || 'place_name_taken' => _Field.name,
    _ => null,
  };

  void _save() => unawaited(
    _saving.run(() async {
      _problem.clear();
      final name = cleanPlaceName(_name.text);
      if (name.isEmpty) return _problem.show('Give it a name.', _Field.name);
      final outcome = await ref.read(placeWritesProvider).rename(widget.place.id, name);
      if (!mounted) return;
      switch (outcome) {
        case Done():
          widget.onSaved();
        case Refused():
          _problem.show(outcome.words ?? 'It was not saved.', _fieldOf(outcome));
        case Dropped():
      }
    }),
  );

  Future<void> _delete() async {
    final deleted = await confirmWrite(
      context,
      id: 'delete',
      barLabel: 'Delete place',
      title: 'Delete this place?',
      text: 'This cannot be undone.',
      keepLabel: 'Keep it',
      confirmLabel: 'Delete place',
      failedText: 'It was not deleted.',
      send: () => ref.read(placeWritesProvider).delete(widget.place.id),
    );
    if (deleted && mounted) widget.onDeleted();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_problem, _saving]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArcadeTextInput(
          id: 'name',
          label: 'Name',
          controller: _name,
          focusNode: _problem.node(_Field.name),
          error: _problem.at(_Field.name),
          busy: _saving.busy,
          onChanged: (_) => _problem.changed(_Field.name),
          onSubmitted: (_) {
            // Flutter takes the focus away at Enter; a browser does not.
            _problem.focus(_Field.name);
            _save();
          },
        ),
        NoteRegion(id: 'save', child: _problem.general == null ? null : Note(_problem.general!)),
        ArcadeButton(id: 'save', label: 'Save', busy: _saving.busy, onPressed: _save),
        ArcadeButton(id: 'delete', label: 'Delete', onPressed: _delete),
      ],
    ),
  );
}

// 5. A list that loads more.

final placeItemsProvider = NotifierProvider.family<PlaceItems, Answer<Pages<ItemRow>>, String>(PlaceItems.new);

class PlaceItems extends Notifier<Answer<Pages<ItemRow>>> with Query<Pages<ItemRow>>, PagedQuery<ItemRow> {
  PlaceItems(this.placeId);
  final String placeId;

  @override
  Answer<Pages<ItemRow>> build() => query(rereadOn: {LiveEvent.items});

  @override
  Future<OnePage<ItemRow>> readPage(HomeganizrApi api, String? cursor, CancelToken cancel) async {
    final page = await api.items.listItems(placeId: placeId, cursor: cursor, cancelToken: cancel);
    return (rows: page.items, next: page.nextCursor);
  }

  @override
  Object idOf(ItemRow row) => row.id;
}
