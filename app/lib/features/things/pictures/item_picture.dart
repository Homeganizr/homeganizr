import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../say.dart';
import 'picture_field.dart';
import 'pictures.dart';

export 'pictures.dart' show PickedPicture;

/// The picture of an item on its form. The one of a new item is held by the form until the first save.
class ItemPicture extends StatefulWidget {
  const ItemPicture({
    super.key,
    this.stored,
    required this.name,
    this.chosen,
    required this.onChoose,
    this.firstNote,
    this.locked = false,
  });

  /// The saved item, or null for a new one.
  final Item? stored;

  /// The name as typed, for the words.
  final String name;
  final PickedPicture? chosen;

  /// A new item's picture was chosen, or taken back.
  final ValueChanged<PickedPicture?> onChoose;

  /// Why the picture that the form held was not saved.
  final String? firstNote;

  /// A new item is being saved with the picture as it was at the press.
  final bool locked;

  @override
  State<ItemPicture> createState() => _ItemPictureState();
}

class _ItemPictureState extends State<ItemPicture> {
  ImageProvider? _preview;

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(ItemPicture old) {
    super.didUpdateWidget(old);
    if (old.chosen == widget.chosen) return;
    _forget();
    _show();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  void _show() => _preview = switch (widget.chosen) {
    final chosen? => chosenPicture(chosen),
    null => null,
  };

  /// Flutter's cache does not keep a picture that nobody saved.
  void _forget() {
    if (_preview case final preview?) unawaited(preview.evict());
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final stored = widget.stored;
    if (stored != null) {
      return PictureField(
        name: stored.name,
        image: switch (stored.picture) {
          final picture? => storedPicture(picture, large: true),
          null => null,
        },
        note: widget.firstNote,
        arriving: widget.firstNote != null,
        // WAITS for "How a write and a form are built" in app/README.md: sending and removing.
        onChosen: (_) {},
        onRemove: () {},
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PictureField(
          name: widget.name.trim().isEmpty ? texts.pictureThisItem : widget.name.trim(),
          image: _preview,
          locked: widget.locked,
          onChosen: (picture) {
            widget.onChoose(picture);
            say(context, texts.pictureChosen);
          },
          // Not stored yet: nothing is erased, so nothing is asked.
          onRemove: () {
            widget.onChoose(null);
            say(context, texts.pictureRemoved);
          },
        ),
        if (widget.chosen != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: PictureHint(texts.pictureChosen)),
      ],
    );
  }
}
