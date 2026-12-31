import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../core/l10n/l10n.dart';
import '../core/session/session.dart';
import '../design/design.dart';
import 'demo_note.dart';
import 'places.dart';
import 'shell_head.dart';
import 'shell_page.dart';

/// An address that the app does not have. A member sees it in the frame. For anybody else it stands alone, and its key
/// leads to sign-in, as every address of a member does.
class NotFoundScreen extends ConsumerWidget {
  const NotFoundScreen({super.key, required this.address});

  final Uri address;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShellHead(texts.notFoundTitle, look: HeadingLook.h1, showAdd: false),
        ArcadeText(texts.notFoundText, style: context.type.body),
        Padding(
          padding: const EdgeInsets.only(top: ArcadeSpace.s5, right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ArcadeButton.link(
              id: 'not-found.now',
              label: texts.notFoundToNow,
              variant: ButtonVariant.primary,
              url: ShellPlace.now.path,
              onPressed: () => context.go(ShellPlace.now.path),
            ),
          ),
        ),
      ],
    );
    final signedIn = ref.watch(sessionProvider.select((session) => session is SignedIn));
    if (signedIn) return ShellPage(here: address, child: content);
    final side = context.isWide ? ArcadeSpace.s6 : ArcadeSpace.s4;
    return Scaffold(
      body: PageScroll(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side, vertical: ArcadeSpace.s7) + MediaQuery.paddingOf(context),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const DemoBanner(), content]),
            ),
          ),
        ),
      ),
    );
  }
}
