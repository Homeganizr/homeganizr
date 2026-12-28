import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/device/device.dart';
import '../../core/form/form_problem.dart';
import '../../core/format/format.dart';
import '../../core/household/places.dart';
import '../../core/household/today.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/write.dart';
import '../../core/session/session_epoch.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import '../tasks/thing_tasks.dart';
import 'items/counting.dart';
import 'items/item_writes.dart';
import 'pictures/item_picture.dart';
import 'pictures/picture_field.dart';
import 'pictures/picture_writes.dart';
import 'pictures/pictures.dart';
import 'pictures/unsent.dart';
import 'pictures/uploads.dart';
import 'place_picker/place_picker.dart';

enum _Field { name, notes, quantity, minimum, expiry }

const _nameLimit = 120;

/// The page of an item: its fields, its picture, and the keys that save, move and delete it.
class ItemForm extends ConsumerStatefulWidget {
  const ItemForm({
    super.key,
    required this.stored,
    this.tasks = const [],
    this.moreTasks = false,
    required this.places,
    required this.home,
    this.placeId,
    this.note,
    required this.onDeleting,
    required this.onGone,
  });

  /// The saved item as it was last read, or null for a new one.
  final Item? stored;

  /// The current tasks that name it, and whether there are more.
  final List<ItemTask> tasks;
  final bool moreTasks;
  final PlaceTree places;
  final Place home;

  /// Where a new item goes until the member chooses another place. Home when null.
  final String? placeId;

  /// Why the last read failed.
  final Widget? note;

  /// This form's own delete is on its way, or it was refused.
  final ValueChanged<bool> onDeleting;

  /// The server does not know the item any more.
  final VoidCallback onGone;

  @override
  ConsumerState<ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends ConsumerState<ItemForm> {
  /// What the member typed. A field that is not in it follows the server, so a change made elsewhere shows there.
  final _draft = <_Field, String>{};
  late final _name = TextEditingController(text: _stored(_Field.name));
  late final _notes = TextEditingController(text: _stored(_Field.notes));
  final _problem = FormProblem(_Field.values);
  final _saving = OnceGuard();
  final _noteKey = GlobalKey();

  /// Where a new item goes.
  late String _chosen = widget.placeId ?? widget.home.id;

  /// The picture of a new item, held until the item has an id.
  PickedPicture? _picture;

  /// That picture is on its way.
  bool _sending = false;

  /// Something is typed as the date that is no date.
  bool _dateUnreadable = false;

  /// Why the picture that the form of the new item held was not saved.
  String? _pictureNote;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = GoRouterState.of(context);
    _editor = LeftEditor.of(state);
    if (state.extra case final String note) {
      _pictureNote = note;
      // Read once, then taken out of the browser's history: Back or a reload must not say it again.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _replace(state.uri.toString());
      });
    }
  }

  @override
  void didUpdateWidget(ItemForm old) {
    super.didUpdateWidget(old);
    for (final (field, controller) in [(_Field.name, _name), (_Field.notes, _notes)]) {
      final text = _value(field);
      if (controller.text != text) controller.text = text;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _problem.dispose();
    _saving.dispose();
    super.dispose();
  }

  String _stored(_Field field) {
    final stored = widget.stored;
    return switch (field) {
          _Field.name => stored?.name,
          _Field.notes => stored?.notes,
          _Field.quantity => stored?.quantity?.toString(),
          _Field.minimum => stored?.minimum?.toString(),
          _Field.expiry => stored?.expiresOn,
        } ??
        '';
  }

  String _value(_Field field) => _draft[field] ?? _stored(field);

  void _typed(_Field field, String text) {
    setState(() {
      if (text == _stored(field)) {
        _draft.remove(field);
      } else {
        _draft[field] = text;
      }
    });
    _problem.changed(field);
  }

  void _dateIsUnreadable(bool unreadable) {
    _dateUnreadable = unreadable;
    // What is half typed is typed too: it does not follow the server.
    if (unreadable) {
      _draft[_Field.expiry] = '';
    } else if (_draft[_Field.expiry] == _stored(_Field.expiry)) {
      _draft.remove(_Field.expiry);
    }
    _problem.changed(_Field.expiry);
  }

  String get _placeId => widget.stored?.placeId ?? _chosen;
  List<Place> get _path => widget.places.pathTo(_placeId);
  String get _inPlace => '/things/${_path.isEmpty ? widget.home.id : _placeId}';

  /// The editor of a task that the item was opened from.
  LeftEditor? _editor;

  /// Where Back, Cancel and a delete lead: to that editor, else to the place of the item.
  String get _back => _editor?.address ?? _inPlace;
  void _goBack() => context.go(_back, extra: _editor?.toExtra());

  /// The form leaves the browser's history: Back does not come to it again.
  void _replace(String address, {Object? extra}) => Router.neglect(context, () => context.go(address, extra: extra));

  /// To the editor that the item was opened from, else to its place, with the item marked there.
  void _leaveSaved(Item item) => switch (_editor) {
    final editor? => _replace(editor.address, extra: editor.toExtra()),
    null => _replace('/things/${item.placeId}?mark=${item.id}'),
  };

  (String, _Field)? _check(AppLocalizations texts) {
    final name = cleanPlaceName(_value(_Field.name));
    if (name.isEmpty || name.runes.length > _nameLimit) return (texts.itemNoteName, _Field.name);
    for (final field in [_Field.quantity, _Field.minimum]) {
      final typed = _value(field);
      if (typed.trim().isNotEmpty && wholeNumber(typed, max: quantityLimit) == null) {
        return (texts.itemNoteNumber, field);
      }
    }
    return _dateUnreadable ? (texts.itemNoteDate, _Field.expiry) : null;
  }

  /// The fields that differ from the server's, and only those. Null when there are none.
  UpdateItemRequest? _changes() {
    String? changed(_Field field) => _value(field) == _stored(field) ? null : _value(field).trim();
    final quantity = changed(_Field.quantity);
    final minimum = changed(_Field.minimum);
    final expiry = changed(_Field.expiry);
    if ([for (final field in _Field.values) changed(field)].nonNulls.isEmpty) return null;
    return UpdateItemRequest(
      name: switch (changed(_Field.name)) {
        final name? => ItemName(name),
        null => null,
      },
      notes: changed(_Field.notes) == null ? null : ItemNotes(_value(_Field.notes)),
      quantity: wholeNumber(quantity ?? ''),
      noQuantity: quantity == '' ? true : null,
      minimum: wholeNumber(minimum ?? ''),
      noMinimum: minimum == '' ? true : null,
      expiresOn: expiry == '' ? null : expiry,
      noExpiry: expiry == '' ? true : null,
    );
  }

  CreateItemRequest _whole() => CreateItemRequest(
    placeId: _chosen,
    name: ItemName(_value(_Field.name).trim()),
    notes: _value(_Field.notes).trim().isEmpty ? null : ItemNotes(_value(_Field.notes)),
    quantity: wholeNumber(_value(_Field.quantity)),
    minimum: wholeNumber(_value(_Field.minimum)),
    expiresOn: _value(_Field.expiry).isEmpty ? null : _value(_Field.expiry),
  );

  _Field? _fieldOf(Refused<Object?> refused) => switch (refused.code) {
    'invalid_name' => _Field.name,
    'invalid_notes' => _Field.notes,
    'invalid_expiry' => _Field.expiry,
    _ => null,
  };

  String _wordsOf(Refused<Object?> refused, AppLocalizations texts) => switch (refused.code) {
    'place_not_found' => texts.pickerParentGone,
    _ => refused.words ?? texts.itemNoteFailed,
  };

  static bool _isItemGone(Refused<Object?> refused) => refused.status == 404 && refused.code != 'place_not_found';

  /// Says [words] at a field, or by the keys: that note may be far from what is on screen, so it comes into view.
  void _say(String words, [_Field? field]) {
    _problem.show(words, field);
    if (field == null) _showNote();
  }

  void _showNote() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _noteKey.currentContext?.findRenderObject()?.showOnScreen());

  void _submitFrom(_Field field) {
    // Flutter takes the focus away at Enter; a browser does not.
    _problem.focus(field);
    _save();
  }

  void _save() => unawaited(
    _saving.run(() async {
      _problem.clear();
      final texts = context.l10n;
      if (_check(texts) case (final words, final field)?) return _say(words, field);
      final stored = widget.stored;
      if (stored == null && _path.isEmpty) return _say(texts.pickerParentGone);
      final changes = stored == null ? null : _changes();
      if (stored != null && changes == null) return _leaveSaved(stored);

      // All of this is read now: the member may have left when it is used.
      final sameSession = ref.read(sessionEpochProvider).mark();
      final writes = ref.read(itemWritesProvider);
      final pictures = ref.read(pictureWritesProvider);
      final report = ref.read(unsentProvider.notifier).reporter();
      final whole = stored == null ? _whole() : null;
      final picture = stored == null ? _picture : null;
      // From this press on, signing out waits for the item and then for its picture.
      final upload = picture == null ? null : ref.read(uploadsProvider).start();

      final Outcome<Item> outcome;
      if (stored == null) {
        outcome = await writes.createItem(whole!);
      } else {
        // Presses still on their way go first: a typed quantity is not to be counted on top of.
        await ref.read(countingProvider.notifier).flushItem(stored.id);
        // Another member may have signed in during the wait: this is not theirs to send.
        if (!sameSession()) return;
        outcome = await writes.updateItem(stored.id, changes!);
      }
      if (outcome is! Done<Item>) upload?.end(saved: false);
      switch (outcome) {
        case Done(data: final saved):
          if (picture != null) {
            if (mounted) {
              setState(() => _sending = true);
              _showNote();
            }
            final sent = await pictures.sendItemPicture(saved.id, picture, upload: upload);
            if (sent is Dropped<Item>) return;
            if (sent is Refused<Item>) {
              // The item is saved. Its own page says why the picture is not, so that Save adds no second item.
              if (!mounted) return report(UnsentPicture(PictureChange.send, name: saved.name, refused: sent));
              return _replace('/things/items/${saved.id}', extra: sendNote(texts, sent));
            }
          }
          if (mounted) _leaveSaved(saved);
        case Refused():
          if (!mounted) return;
          if (stored != null && _isItemGone(outcome)) return widget.onGone();
          _say(_wordsOf(outcome, texts), _fieldOf(outcome));
        case Dropped():
      }
    }),
  );

  Future<void> _choosePlace() async {
    final texts = context.l10n;
    final stored = widget.stored;
    Item? moved;
    final chosen = await showPlacePicker(
      context,
      title: stored == null ? texts.itemChooseTitle : texts.pickerMoveTitle(name: stored.name),
      start: _placeId,
      confirmLabel: (_) => stored == null ? texts.itemChooseKey : texts.pickerMoveHere,
      current: stored == null ? null : () => widget.stored?.placeId,
      send: stored == null ? null : (to) => _move(stored.id, to, texts, onMoved: (item) => moved = item),
    );
    if (chosen == null || !mounted) return;
    if (moved case final moved?) announce(texts.itemMoved(name: moved.name, place: chosen.name));
    if (stored != null) return;
    setState(() => _chosen = chosen.id);
    _problem.clear();
  }

  /// Moves the item at once: this is no part of Save.
  Future<String?> _move(String itemId, Place to, AppLocalizations texts, {required ValueChanged<Item> onMoved}) async {
    final outcome = await ref.read(itemWritesProvider).moveItem(itemId, placeId: to.id);
    if (!mounted) return null;
    switch (outcome) {
      case Done(data: final moved):
        onMoved(moved);
      case Refused() when _isItemGone(outcome):
        widget.onGone();
      case Refused():
        return _wordsOf(outcome, texts);
      case Dropped():
    }
    return null;
  }

  Future<void> _delete(Item stored) async {
    final texts = context.l10n;
    final (back, extra) = (_back, _editor?.toExtra());
    final deleted = await confirmWrite(
      context,
      id: 'item.delete',
      barLabel: texts.itemDeleteKey,
      title: texts.itemDeleteTitle(name: stored.name),
      text: texts.itemDeleteText(place: _path.lastOrNull?.name ?? widget.home.name),
      keepLabel: texts.placesKeepKey,
      confirmLabel: texts.itemDeleteKey,
      failedText: texts.itemNoteFailed,
      send: () async {
        widget.onDeleting(true);
        final outcome = await ref.read(itemWritesProvider).deleteItem(stored.id);
        if (outcome is Refused<void> && mounted) widget.onDeleting(false);
        return outcome;
      },
    );
    if (deleted && mounted) _replace(back, extra: extra);
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: Listenable.merge([_problem, _saving]), builder: (context, _) => _page(context));

  Widget _page(BuildContext context) {
    final texts = context.l10n;
    final stored = widget.stored;
    final busy = _saving.busy;
    final back = _back;
    final save = ArcadeButton(
      id: 'item.save',
      label: texts.itemSaveKey,
      variant: ButtonVariant.primary,
      block: !context.isComputer,
      busy: busy,
      onPressed: _save,
    );
    final cancel = ArcadeButton.link(
      id: 'item.cancel',
      label: texts.placesCancelKey,
      url: back,
      block: !context.isComputer,
      onPressed: _goBack,
    );
    final said = _problem.general;
    return ShellPage(
      menuOnPhone: false,
      onBack: _goBack,
      formKeys: FormKeys(main: save, others: [cancel], equal: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ArcadeButton.link(
                id: 'item.back',
                label: texts.itemBack,
                icon: ArcadeIcons.back,
                size: ButtonSize.sm,
                url: back,
                onPressed: _goBack,
              ),
            ),
          ),
          ShellHead(
            stored == null ? texts.itemNewTitle : texts.itemEditTitle,
            eyebrow: texts.itemEyebrow,
            look: HeadingLook.h1,
            showAdd: false,
          ),
          NoteRegion(
            id: 'item.load',
            child: switch (widget.note) {
              final note? => Padding(
                padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                child: note,
              ),
              null => null,
            },
          ),
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _what(texts, busy: busy),
                  const SizedBox(height: 18),
                  _howMany(texts, busy: busy),
                  const SizedBox(height: 18),
                  Panel(
                    id: 'item.picture',
                    number: 3,
                    title: texts.pictureTitle,
                    child: ItemPicture(
                      stored: stored,
                      name: _value(_Field.name),
                      chosen: _picture,
                      onChoose: (picture) => setState(() => _picture = picture),
                      firstNote: _pictureNote,
                      locked: stored == null && busy,
                    ),
                  ),
                  NoteRegion(
                    key: _noteKey,
                    id: 'item.save',
                    gap: 18,
                    child: _sending
                        ? PictureHint(texts.pictureSending)
                        : said == null
                        ? null
                        : Note(said, look: NoteLook.field),
                  ),
                  // Side by side: FormKeys would stand them under each other here.
                  if (context.isComputer)
                    Padding(
                      padding: const EdgeInsets.only(top: 18, right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                      child: Wrap(spacing: ArcadeSpace.s4, runSpacing: ArcadeSpace.s4, children: [save, cancel]),
                    ),
                  if (stored != null) ...[
                    const SizedBox(height: 18),
                    _tasksPanel(texts),
                    const SizedBox(height: 18),
                    _deletePanel(texts, stored, busy: busy),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _what(AppLocalizations texts, {required bool busy}) => Panel(
    id: 'item.what',
    number: 1,
    title: texts.itemWhatPanel,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 18,
      children: [
        ArcadeTextInput(
          id: 'item.name',
          label: texts.itemName,
          look: TextInputLook.title,
          controller: _name,
          focusNode: _problem.node(_Field.name),
          error: _problem.at(_Field.name),
          busy: busy,
          inputFormatters: [LengthLimitingTextInputFormatter(600)],
          onChanged: (text) => _typed(_Field.name, text),
          onSubmitted: (_) => _submitFrom(_Field.name),
        ),
        _Where(path: _path, isStored: widget.stored != null, busy: busy, onChange: () => unawaited(_choosePlace())),
        ArcadeTextInput(
          id: 'item.notes',
          label: texts.itemNotes,
          placeholder: texts.itemNotesPlaceholder,
          multiline: true,
          controller: _notes,
          focusNode: _problem.node(_Field.notes),
          error: _problem.at(_Field.notes),
          busy: busy,
          inputFormatters: [LengthLimitingTextInputFormatter(4000)],
          onChanged: (text) => _typed(_Field.notes, text),
        ),
      ],
    ),
  );

  Widget _howMany(AppLocalizations texts, {required bool busy}) {
    Widget number(_Field field, String id, String label) => ArcadeNumberField(
      id: id,
      label: label,
      value: _value(field),
      max: quantityLimit,
      focusNode: _problem.node(field),
      // The field is narrow: its words stand under both.
      invalidBecause: _problem.at(field),
      busy: busy,
      onChanged: (text) => _typed(field, text),
      onSubmitted: () => _submitFrom(field),
    );
    final wrong = _problem.at(_Field.quantity) ?? _problem.at(_Field.minimum);
    return Panel(
      id: 'item.count',
      number: 2,
      title: texts.itemCountPanel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: ArcadeSpace.s4,
            runSpacing: ArcadeSpace.s4,
            children: [
              number(_Field.quantity, 'item.quantity', texts.itemQuantity),
              number(_Field.minimum, 'item.minimum', texts.itemMinimum),
            ],
          ),
          NoteRegion(
            id: 'item.numbers',
            gap: 8,
            child: wrong == null ? null : Note(wrong, look: NoteLook.field),
          ),
          const SizedBox(height: 8),
          ArcadeText(texts.itemOptional, style: context.type.small),
          const SizedBox(height: 18),
          ArcadeDateField(
            id: 'item.expiry',
            label: texts.itemExpiry,
            words: dateWords(context, ref.watch(formatProvider)),
            value: _value(_Field.expiry).isEmpty ? null : _value(_Field.expiry),
            today: ref.watch(householdDayProvider),
            clearable: true,
            focusNode: _problem.node(_Field.expiry),
            error: _problem.at(_Field.expiry),
            busy: busy,
            onChanged: (day) => _typed(_Field.expiry, day ?? ''),
            onUnreadable: _dateIsUnreadable,
            onSubmitted: () => _submitFrom(_Field.expiry),
          ),
        ],
      ),
    );
  }

  Widget _tasksPanel(AppLocalizations texts) => PageSection(
    id: 'item.tasks',
    label: texts.itemTasksPanel,
    child: Panel(
      id: 'item.tasks',
      number: 4,
      title: texts.itemTasksPanel,
      child: ThingTasks(
        tasks: widget.tasks,
        more: widget.moreTasks,
        none: texts.itemTasksNone,
        today: ref.watch(householdDayProvider) ?? dayOnDevice(ref.watch(deviceTimeProvider).now()),
      ),
    ),
  );

  Widget _deletePanel(AppLocalizations texts, Item stored, {required bool busy}) => Panel(
    id: 'item.delete',
    number: 5,
    title: texts.itemDeletePanel,
    child: FlexWrap(
      columnGap: 20,
      rowGap: ArcadeSpace.s3,
      children: [
        // It takes the room that is left: the key stands at the end of its line, or under it at the start.
        FlexItem(grow: true, child: ArcadeText(texts.itemDeleteHint, style: context.type.bodyDim)),
        ArcadeButton(
          id: 'item.delete',
          label: texts.itemDeleteKey,
          variant: ButtonVariant.discard,
          busy: busy,
          onPressed: () => unawaited(_delete(stored)),
        ),
      ],
    ),
  );
}

/// Where the item is, with its path, and the key that changes it.
class _Where extends StatelessWidget {
  const _Where({required this.path, required this.isStored, required this.busy, required this.onChange});

  /// From Home down. Empty when the place is gone.
  final List<Place> path;
  final bool isStored;
  final bool busy;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        ArcadeText(texts.itemWhere, style: context.type.fieldLabel),
        Face(
          look: FaceLook(face: colors.surfacePage, edge: colors.borderLine),
          padding: const EdgeInsets.all(ArcadeSpace.s3),
          child: FlexWrap(
            columnGap: ArcadeSpace.s3,
            rowGap: ArcadeSpace.s3,
            children: [
              FlexItem(
                grow: true,
                child: ArcadeText.rich(
                  path.isEmpty
                      ? TextSpan(text: texts.itemNoPlace)
                      : TextSpan(
                          children: [
                            for (final (index, place) in path.indexed) ...[
                              if (index > 0)
                                TextSpan(
                                  text: ' › ',
                                  style: TextStyle(color: colors.textFaint),
                                ),
                              TextSpan(text: place.name),
                            ],
                          ],
                        ),
                  style: context.type.body,
                ),
              ),
              ArcadeButton(
                id: 'item.place',
                label: isStored ? texts.itemMoveKey : texts.itemChangePlace,
                semanticLabel: isStored ? texts.itemMoveName : null,
                variant: ButtonVariant.secondary,
                size: ButtonSize.sm,
                busy: busy,
                onPressed: onChange,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
