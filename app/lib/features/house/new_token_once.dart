import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/server/server_origin.dart';
import '../../design/design.dart';

/// A new token, shown once in place of the form that made it.
///
/// The secret stays in [secret], which belongs to the form. This view makes no copy of it, except the one that "Copy"
/// puts on the clipboard. The form empties [secret] and takes this view away at "Done".
class NewTokenOnce extends ConsumerStatefulWidget {
  const NewTokenOnce({
    super.key,
    required this.secret,
    required this.goodUntil,
    required this.heading,
    required this.onDone,
  });

  final TextEditingController secret;

  /// The day on which it stops working, in words.
  final String goodUntil;

  /// The heading's node. The form moves the focus to it. Make it with `skipTraversal: true`.
  final FocusNode heading;
  final VoidCallback onDone;

  @override
  ConsumerState<NewTokenOnce> createState() => _NewTokenOnceState();
}

class _NewTokenOnceState extends ConsumerState<NewTokenOnce> {
  final _field = FocusNode(debugLabel: 'the new token');

  /// Whether the last press of "Copy" worked. Null before the first.
  bool? _copied;
  final _secret = SecretOnScreen()..shows = true;

  @override
  void dispose() {
    _secret.shows = false;
    _field.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    bool copied;
    try {
      await copySecret(widget.secret.text);
      copied = true;
    } on Object {
      copied = false; // The device refused. What it said is not kept.
    }
    if (!mounted) return;
    setState(() => _copied = copied);
    if (copied) return;
    _field.requestFocus();
    // After the field's own choice of what to select when it gets the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.secret.selection = TextSelection(baseOffset: 0, extentOffset: widget.secret.text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.token-once',
      label: texts.agentsOnceTitle,
      child: Face(
        look: FaceLook(face: colors.surfaceWell, edge: colors.stateLit, shadows: [CssShadow.glow(colors.actionGlow)]),
        padding: const EdgeInsets.all(ArcadeSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ArcadeSpace.s3,
          children: [
            FocusTarget(node: widget.heading, child: SmallLabel(texts.agentsOnceTitle, headingLevel: 4)),
            ArcadeText(texts.agentsOnceText, style: context.type.body),
            ArcadeTextInput(
              id: 'token.secret',
              label: texts.agentsOnceTokenLabel,
              controller: widget.secret,
              focusNode: _field,
              readOnly: true,
              autocorrect: false,
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                  child: ArcadeButton(
                    id: 'token.copy',
                    label: texts.agentsOnceCopyKey,
                    variant: ButtonVariant.primary,
                    size: ButtonSize.sm,
                    onPressed: () => unawaited(_copy()),
                  ),
                ),
                NoteRegion(
                  id: 'token.copy',
                  gap: ArcadeSpace.s3,
                  child: switch (_copied) {
                    null => null,
                    true => ArcadeText(
                      texts.agentsOnceCopied,
                      style: context.type.body.copyWith(color: colors.textStrong),
                    ),
                    false => ArcadeText(
                      texts.agentsOnceCopyFailed,
                      style: context.type.body.copyWith(color: colors.textStrong),
                    ),
                  },
                ),
              ],
            ),
            ArcadeTextInput(
              id: 'token.address',
              label: texts.agentsOnceAddressLabel,
              hint: texts.agentsOnceAddressHint,
              initialValue: '${ref.read(serverOriginProvider)}/mcp',
              readOnly: true,
              autocorrect: false,
            ),
            ArcadeText(texts.agentsOnceGoodUntil(date: widget.goodUntil), style: context.type.small),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'token.done',
                  label: texts.agentsOnceDoneKey,
                  variant: ButtonVariant.secondary,
                  onPressed: widget.onDone,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
