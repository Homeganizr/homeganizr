import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'items/date_field_stand_in.dart';

/// The fields and the keys of an item.
// STAND-IN: the layout only. What is typed, Save, "Change place", "Move", "Delete item" and the picture wait for the
// shared way to write a form.
class ItemForm extends StatelessWidget {
  const ItemForm({super.key, required this.stored, required this.path, required this.back});

  /// The saved item, or null for a new one.
  final Item? stored;

  /// From Home down to the item's place. Empty when that place is gone.
  final List<Place> path;

  /// Where Cancel leads.
  final String back;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final stored = this.stored;
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            Panel(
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
                    initialValue: stored?.name,
                  ),
                  _Where(path: path, isStored: stored != null),
                  ArcadeTextInput(
                    id: 'item.notes',
                    label: texts.itemNotes,
                    placeholder: texts.itemNotesPlaceholder,
                    multiline: true,
                    initialValue: stored?.notes,
                  ),
                ],
              ),
            ),
            Panel(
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
                      for (final (id, label, number) in [
                        ('item.quantity', texts.itemQuantity, stored?.quantity),
                        ('item.minimum', texts.itemMinimum, stored?.minimum),
                      ])
                        ArcadeTextInput(
                          id: id,
                          label: label,
                          look: TextInputLook.number,
                          keyboardType: TextInputType.number,
                          initialValue: number?.toString(),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ArcadeText(texts.itemOptional, style: context.type.small),
                  const SizedBox(height: 18),
                  DateFieldStandIn(id: 'item.expiry', label: texts.itemExpiry, value: stored?.expiresOn),
                ],
              ),
            ),
            Panel(
              id: 'item.picture',
              number: 3,
              title: texts.pictureTitle,
              child: ArcadeText(texts.pictureHint, style: context.type.small),
            ),
            _Actions(back: back),
            if (stored != null)
              Panel(
                id: 'item.delete',
                number: 4,
                title: texts.itemDeletePanel,
                child: FlexWrap(
                  columnGap: 20,
                  rowGap: ArcadeSpace.s3,
                  children: [
                    ArcadeText(texts.itemDeleteHint, style: context.type.bodyDim),
                    FlexItem(
                      pushToEnd: true,
                      child: Padding(
                        padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                        child: ArcadeButton(
                          id: 'item.delete',
                          label: texts.itemDeleteKey,
                          variant: ButtonVariant.discard,
                          onPressed: null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Where the item is, with its path, and the key that changes it.
class _Where extends StatelessWidget {
  const _Where({required this.path, required this.isStored});

  final List<Place> path;
  final bool isStored;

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
              if (path.isEmpty)
                ArcadeText(texts.itemNoPlace, style: context.type.body)
              else
                ArcadeText.rich(
                  TextSpan(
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
              FlexItem(
                pushToEnd: true,
                child: Padding(
                  padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                  child: ArcadeButton(
                    id: 'item.place',
                    label: isStored ? texts.itemMoveKey : texts.itemChangePlace,
                    semanticLabel: isStored ? texts.itemMoveName : null,
                    variant: ButtonVariant.secondary,
                    size: ButtonSize.sm,
                    onPressed: null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Save and Cancel.
// STAND-IN: on a phone they stand in the form until the shared slot for keys pinned at the bottom is there.
class _Actions extends StatelessWidget {
  const _Actions({required this.back});

  final String back;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final phone = !context.isComputer;
    final keys = [
      ArcadeButton(
        id: 'item.save',
        label: texts.itemSaveKey,
        variant: ButtonVariant.primary,
        block: phone,
        onPressed: null,
      ),
      ArcadeButton.link(
        id: 'item.cancel',
        label: texts.placesCancelKey,
        block: phone,
        url: back,
        onPressed: () => context.go(back),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
      child: FlexWrap(
        columnGap: phone ? ArcadeSpace.s3 : ArcadeSpace.s4,
        rowGap: ArcadeSpace.s3,
        children: [for (final key in keys) phone ? FlexItem(basis: 120, grow: true, child: key) : key],
      ),
    );
  }
}
