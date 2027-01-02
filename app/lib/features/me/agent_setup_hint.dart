import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device/window.dart';
import '../../core/l10n/l10n.dart';
import '../../core/server/server_feature.dart';
import '../../core/server/server_origin.dart';
import '../../design/design.dart';
import '../../shell/server_too_old_note.dart';

/// The address, on the server, of the page that tells an agent how to connect. It is the server's `agentsetup.Path`.
const agentSetupPath = '/mcp-setup.md';

/// A line about that page, the key that copies its link and, in a browser, a link that opens it. On a server that is too
/// old to have the page, a note says so instead.
class AgentSetupHint extends ConsumerStatefulWidget {
  const AgentSetupHint({super.key, required this.id});

  /// Its name for tests: `button.<id>.copy`, `note.<id>.copy`, `link.<id>.open` and `note.server-too-old.<id>`.
  final String id;

  @override
  ConsumerState<AgentSetupHint> createState() => _AgentSetupHintState();
}

class _AgentSetupHintState extends ConsumerState<AgentSetupHint> {
  /// Whether the last press of "Copy link" worked. Null before the first.
  bool? _copied;

  Future<void> _copy(String link) async {
    bool copied;
    try {
      await Clipboard.setData(ClipboardData(text: link));
      copied = true;
    } on Object {
      copied = false;
    }
    if (mounted) setState(() => _copied = copied);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(serverHasProvider(ServerFeature.agentSetupPage))) return ServerTooOldNote(widget.id);
    final texts = context.l10n;
    final page = ref.watch(browserPageProvider);
    final link = '${ref.watch(serverOriginProvider)}$agentSetupPath';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArcadeText(texts.agentsSetupLine, style: context.type.bodyDim),
        const SizedBox(height: ArcadeSpace.s3),
        Wrap(
          spacing: ArcadeSpace.s4,
          runSpacing: ArcadeSpace.s3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
              child: ArcadeButton(
                id: '${widget.id}.copy',
                label: texts.agentsSetupCopyKey,
                variant: ButtonVariant.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(_copy(link)),
              ),
            ),
            if (page.canOpenTab)
              TextLink(
                texts.agentsSetupOpenLink,
                id: '${widget.id}.open',
                url: link,
                onPressed: () => page.openTab(link),
              ),
          ],
        ),
        // Outside the spacing: empty, it takes no room.
        NoteRegion(
          id: '${widget.id}.copy',
          gap: ArcadeSpace.s3,
          child: switch (_copied) {
            null => null,
            final copied => ArcadeText(
              copied ? texts.agentsSetupCopied : texts.agentsSetupCopyFailed(link: link),
              style: context.type.body.copyWith(color: context.colors.textStrong),
            ),
          },
        ),
      ],
    );
  }
}
