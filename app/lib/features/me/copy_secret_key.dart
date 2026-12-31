import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

/// "Copy", for a secret that is on the screen, with what came of it. It keeps no copy of the secret, except the one that
/// a press puts on the clipboard.
class CopySecretKey extends StatefulWidget {
  const CopySecretKey({super.key, required this.id, required this.secret, this.others = const []});

  /// `button.<id>`, and `note.<id>` for what came of it.
  final String id;
  final String secret;

  /// More keys beside it.
  final List<Widget> others;

  @override
  State<CopySecretKey> createState() => _CopySecretKeyState();
}

class _CopySecretKeyState extends State<CopySecretKey> {
  /// Whether the last press worked. Null before the first.
  bool? _copied;

  Future<void> _copy() async {
    bool copied;
    try {
      await copySecret(widget.secret);
      copied = true;
    } on Object {
      copied = false; // The device refused. What it said is not kept.
    }
    if (mounted) setState(() => _copied = copied);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
          child: Wrap(
            spacing: ArcadeSpace.s3,
            runSpacing: ArcadeSpace.s3,
            children: [
              ArcadeButton(
                id: widget.id,
                label: texts.agentsOnceCopyKey,
                size: ButtonSize.sm,
                onPressed: () => unawaited(_copy()),
              ),
              ...widget.others,
            ],
          ),
        ),
        NoteRegion(
          id: widget.id,
          gap: ArcadeSpace.s3,
          child: switch (_copied) {
            null => null,
            final copied => ArcadeText(
              copied ? texts.agentsOnceCopied : texts.twoStepCopyFailed,
              style: context.type.bodyStrong,
            ),
          },
        ),
      ],
    );
  }
}
