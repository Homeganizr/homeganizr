import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/server/server_health.dart';
import '../../../core/session/session_epoch.dart';
import '../../../design/design.dart';
import '../../../shell/demo_note.dart';
import '../../../shell/shell.dart';
import '../camera_problem.dart';
import 'picture_device.dart';
import 'pictures.dart';

/// One picture: shown, added from the camera or a file, replaced or removed. It chooses and refuses files; what happens
/// to a chosen one is for the widget around it.
class PictureField extends ConsumerStatefulWidget {
  const PictureField({
    super.key,
    required this.name,
    required this.image,
    required this.onChosen,
    required this.onRemove,
    this.sending = false,
    this.locked = false,
    this.note,
    this.arriving = false,
    this.fileKey,
  });

  /// What is pictured, for the words.
  final String name;

  /// The picture to show, if there is one.
  final ImageProvider? image;
  final ValueChanged<PickedPicture> onChosen;
  final VoidCallback onRemove;

  /// A picture is on its way: the keys wait, and a line says so.
  final bool sending;

  /// The keys take nothing.
  final bool locked;

  /// Why the last change failed.
  final String? note;

  /// [note] is why the picture chosen before this screen was not saved: it comes into view and takes the focus, so that
  /// it is seen and read.
  final bool arriving;

  /// The focus of the key that is always there.
  final FocusNode? fileKey;

  @override
  ConsumerState<PictureField> createState() => _PictureFieldState();
}

class _PictureFieldState extends ConsumerState<PictureField> {
  final _field = FocusNode(debugLabel: 'picture', skipTraversal: true, canRequestFocus: false);
  FocusNode? _ownKey;
  FocusNode get _fileKey => widget.fileKey ?? (_ownKey ??= FocusNode(debugLabel: 'choose a picture'));
  final _noteNode = FocusNode(debugLabel: 'picture note', skipTraversal: true);
  final _read = OnceGuard();

  /// Why the file that was chosen last is not sent.
  String? _refusal;

  @override
  void initState() {
    super.initState();
    if (!widget.arriving || widget.note == null) return;
    // After the heading of the page, which takes the focus as the page opens.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (!mounted) return;
        _noteNode.requestFocus();
        _noteNode.context?.findRenderObject()?.showOnScreen();
      }),
    );
  }

  @override
  void didUpdateWidget(PictureField old) {
    super.didUpdateWidget(old);
    if (widget.note != old.note && widget.note != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _noteNode.context?.findRenderObject()?.showOnScreen());
    }
    // "Remove" goes with the picture: the keyboard goes to the key that stays.
    if (old.image != null && widget.image == null && _field.hasFocus) moveKeyboard(_fileKey, scope: _fileKey);
  }

  @override
  void dispose() {
    _field.dispose();
    _ownKey?.dispose();
    _noteNode.dispose();
    _read.dispose();
    super.dispose();
  }

  bool get _off => widget.sending || widget.locked || _read.busy;

  Future<void> _choose({required bool camera}) async {
    if (_off) return;
    // Behind the camera or the files no frame is drawn: this page can still be there when the session has changed.
    final sameSession = ref.read(sessionEpochProvider).mark();
    final OfferedFile? file;
    try {
      file = await ref.read(pictureDeviceProvider).choose(camera: camera);
    } on Object catch (problem) {
      if (!mounted) return;
      final texts = context.l10n;
      return setState(
        () => _refusal = switch (problem) {
          CameraProblem.refused => texts.cameraRefused,
          CameraProblem.none => texts.cameraNone,
          _ => texts.pictureFailed,
        },
      );
    }
    if (file == null || !mounted || _off) return;
    final read = file.read;
    final texts = context.l10n;
    switch (pictureProblem(file)) {
      case PictureProblem.type:
        return setState(() => _refusal = texts.pictureWrongType);
      case PictureProblem.size:
        return setState(() => _refusal = texts.pictureTooLarge);
      case null:
        setState(() => _refusal = null);
    }
    await _read.run(() async {
      try {
        final picked = PickedPicture(await read());
        if (mounted && sameSession() && !widget.locked) widget.onChosen(picked);
      } on Object {
        // The file is gone, or the device refuses it.
        if (mounted) setState(() => _refusal = context.l10n.pictureFailed);
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: _read, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final texts = context.l10n;
    final image = widget.image;
    final shown = image != null;
    final touch = ref.watch(pictureDeviceProvider).hasCamera;
    // A public demo takes no picture. One that is there can be removed.
    final isPublic = ref.watch(isPublicDemoProvider);
    final note = widget.sending ? null : _refusal ?? widget.note;
    final keys = Padding(
      key: const ValueKey('keys'),
      padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          if (touch && !isPublic)
            ArcadeButton(
              key: const ValueKey('camera'),
              id: 'picture.camera',
              label: texts.pictureTakePhoto,
              semanticLabel: shown ? texts.pictureTakePhotoReplace : null,
              size: ButtonSize.sm,
              busy: _off,
              onPressed: () => unawaited(_choose(camera: true)),
            ),
          if (!isPublic)
            ArcadeButton(
              key: const ValueKey('file'),
              id: 'picture.file',
              label: touch
                  ? texts.pictureChooseFile
                  : shown
                  ? texts.pictureReplace
                  : texts.pictureAdd,
              semanticLabel: !shown
                  ? null
                  : touch
                  ? texts.pictureChooseFileReplace
                  : texts.pictureReplaceName,
              size: ButtonSize.sm,
              busy: _off,
              focusNode: _fileKey,
              onPressed: () => unawaited(_choose(camera: false)),
            ),
          if (shown)
            ArcadeButton(
              key: const ValueKey('remove'),
              id: 'picture.remove',
              label: texts.pictureRemove,
              semanticLabel: texts.pictureRemoveName,
              variant: ButtonVariant.discard,
              size: ButtonSize.sm,
              busy: _off,
              onPressed: () {
                if (_refusal != null) setState(() => _refusal = null);
                widget.onRemove();
              },
            ),
        ],
      ),
    );
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Focus(
          focusNode: _field,
          includeSemantics: false,
          child: CustomPaint(
            painter: shown ? null : _Dashes(context.colors.borderKey),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(shown ? 0 : 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (image != null)
                    Padding(
                      key: const ValueKey('frame'),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _Frame(
                        image: image,
                        label: texts.pictureOf(name: widget.name),
                      ),
                    ),
                  if (shown || !isPublic) keys,
                  if (isPublic)
                    Padding(
                      key: const ValueKey('demo'),
                      padding: EdgeInsets.only(top: shown ? 12 : 0),
                      // It has the focus of the keys that are not there, for when "Remove" goes with the picture.
                      child: FocusTarget(node: _fileKey, child: const DemoNote('picture')),
                    )
                  else if (!shown)
                    Padding(
                      key: const ValueKey('hint'),
                      padding: const EdgeInsets.only(top: 12),
                      child: PictureHint(texts.pictureHint),
                    ),
                  NoteRegion(
                    key: const ValueKey('note'),
                    id: 'picture.field',
                    gap: 12,
                    child: widget.sending
                        ? PictureHint(texts.pictureSending)
                        : note == null
                        ? null
                        : FocusTarget(
                            node: _noteNode,
                            child: Note(note, look: NoteLook.field),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet line beside a picture.
class PictureHint extends StatelessWidget {
  const PictureHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      ArcadeText(text, style: context.type.small.copyWith(color: context.colors.textDim));
}

/// The picture, cut to its frame. When it does not load, a line stands in its place, never a broken image.
class _Frame extends StatelessWidget {
  const _Frame({required this.image, required this.label});

  final ImageProvider image;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AspectRatio(
      aspectRatio: 8 / 5,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.surfaceWell,
          border: Border.all(color: colors.borderLine, width: 2),
          borderRadius: BorderRadius.circular(ArcadeRadius.md),
        ),
        child: Image(
          image: image,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          // The old picture stays until the new one is there.
          gaplessPlayback: true,
          excludeFromSemantics: true,
          frameBuilder: (context, child, _, _) =>
              Semantics(container: true, identifier: 'image.picture', image: true, label: label, child: child),
          errorBuilder: (context, _, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(ArcadeSpace.s3),
              child: ArcadeText(
                context.l10n.pictureLoadFailed,
                textAlign: TextAlign.center,
                style: context.type.body.copyWith(color: colors.textDim),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The dashed box around the keys while there is no picture.
class _Dashes extends CustomPainter {
  const _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(box, const Radius.circular(ArcadeRadius.md)));
    paintDashedSides(canvas, box, color, 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}
