import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/server/server_origin.dart';
import '../../design/design.dart';

/// How to connect an assistant that signs the member in: the address it needs, and the key that copies it.
class ConnectAssistant extends ConsumerStatefulWidget {
  const ConnectAssistant({super.key});

  @override
  ConsumerState<ConnectAssistant> createState() => _ConnectAssistantState();
}

class _ConnectAssistantState extends ConsumerState<ConnectAssistant> {
  final _field = FocusNode(debugLabel: 'the address for an assistant');

  /// Whether the last press of "Copy" worked. Null before the first.
  bool? _copied;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _copy(String address) async {
    bool copied;
    try {
      await Clipboard.setData(ClipboardData(text: address));
      copied = true;
    } on Object {
      copied = false;
    }
    if (mounted) setState(() => _copied = copied);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final address = '${ref.watch(serverOriginProvider)}/mcp';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArcadeText(texts.agentsConnectLine, style: context.type.bodyDim),
        const SizedBox(height: ArcadeSpace.s3),
        ArcadeTextInput(
          id: 'agents.address',
          label: texts.agentsConnectAddressLabel,
          initialValue: address,
          focusNode: _field,
          readOnly: true,
          autocorrect: false,
        ),
        const SizedBox(height: ArcadeSpace.s3),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
            child: ArcadeButton(
              id: 'agents.address.copy',
              label: texts.agentsOnceCopyKey,
              semanticLabel: texts.agentsConnectCopyName,
              variant: ButtonVariant.secondary,
              size: ButtonSize.sm,
              onPressed: () => unawaited(_copy(address)),
            ),
          ),
        ),
        // Outside the spacing: empty, it takes no room.
        NoteRegion(
          id: 'agents.address.copy',
          gap: ArcadeSpace.s3,
          child: switch (_copied) {
            null => null,
            final copied => ArcadeText(
              copied ? texts.agentsOnceCopied : texts.agentsConnectCopyFailed,
              style: context.type.body.copyWith(color: context.colors.textStrong),
            ),
          },
        ),
      ],
    );
  }
}
