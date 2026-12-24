import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/confirm_write.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import '../say.dart';
import 'picture_field.dart';
import 'pictures.dart';
import 'unsent.dart';

/// The picture of a place or of a saved item. A chosen file is sent at once, and removing asks first.
class StoredPictureField extends ConsumerStatefulWidget {
  const StoredPictureField({
    super.key,
    required this.name,
    required this.picture,
    required this.send,
    required this.remove,
    this.firstNote,
  });

  /// What is pictured, for the words.
  final String name;
  final Picture? picture;
  final Future<Outcome<Object?>> Function(PickedPicture picture) send;
  final Future<Outcome<Object?>> Function() remove;

  /// Why the picture chosen before this screen was not saved.
  final String? firstNote;

  @override
  ConsumerState<StoredPictureField> createState() => _StoredPictureFieldState();
}

class _StoredPictureFieldState extends ConsumerState<StoredPictureField> {
  final _sending = OnceGuard();
  final _fileKey = FocusNode(debugLabel: 'choose a picture');
  late String? _note = widget.firstNote;

  @override
  void dispose() {
    _sending.dispose();
    _fileKey.dispose();
    super.dispose();
  }

  Future<void> _send(PickedPicture picture) => _sending.run(() async {
    setState(() => _note = null);
    final name = widget.name;
    final report = ref.read(unsentProvider.notifier).reporter();
    final outcome = await widget.send(picture);
    switch (outcome) {
      case Refused():
        if (!mounted) return report(UnsentPicture(PictureChange.send, name: name, refused: outcome));
        setState(() => _note = sendNote(context.l10n, outcome));
      case Done():
        if (mounted) say(context, context.l10n.pictureSaved);
      case Dropped():
    }
  });

  Future<void> _remove() async {
    setState(() => _note = null);
    final texts = context.l10n;
    final name = widget.name;
    final report = ref.read(unsentProvider.notifier).reporter();
    final removed = await confirmWrite(
      context,
      id: 'picture.remove',
      barLabel: texts.pictureRemoveBar,
      title: texts.pictureRemoveTitle,
      text: texts.pictureRemoveText(name: name),
      keepLabel: texts.pictureKeepKey,
      confirmLabel: texts.pictureRemoveBar,
      failedText: texts.pictureRemoveFailed,
      send: () async {
        final outcome = await widget.remove();
        // The member went back meanwhile: the dialog goes too.
        if (outcome is Refused<Object?> && !mounted) {
          report(UnsentPicture(PictureChange.remove, name: name, refused: outcome));
        }
        return outcome;
      },
    );
    if (!removed || !mounted) return;
    // Once the dialog has left the page: a browser hears what is said while it is there from inside it, and loses it.
    // "Remove" went with the picture. The dialog first gives the focus back to it, and then the page takes it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (!mounted) return;
        say(context, texts.pictureRemoved);
        _fileKey.requestFocus();
      }),
    );
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sending,
    builder: (context, _) => PictureField(
      name: widget.name,
      image: switch (widget.picture) {
        final picture? => storedPicture(picture, large: true),
        null => null,
      },
      sending: _sending.busy,
      note: _note,
      arriving: widget.firstNote != null,
      fileKey: _fileKey,
      onChosen: (picture) => unawaited(_send(picture)),
      onRemove: () => unawaited(_remove()),
    ),
  );
}
