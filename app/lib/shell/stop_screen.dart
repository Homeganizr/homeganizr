import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/l10n.dart';
import '../design/design.dart';

/// A screen that stands in the place of the whole app, when the app cannot go on: one card, with a heading that takes the
/// focus, a few words and the keys that lead out.
///
/// It needs no router, no navigator and no frame.
class StopScreen extends StatefulWidget {
  const StopScreen({super.key, required this.title, this.words = const [], required this.keys});

  final String title;

  /// One paragraph each.
  final List<String> words;
  final List<Widget> keys;

  @override
  State<StopScreen> createState() => _StopScreenState();
}

class _StopScreenState extends State<StopScreen> {
  final _heading = FocusNode(debugLabel: 'heading of the stop screen', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _heading.requestFocus();
    });
  }

  @override
  void dispose() {
    _heading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final narrow = MediaQuery.sizeOf(context).width < 480;
    return Title(
      title: context.l10n.appTitleWithPage(page: widget.title),
      color: colors.surfacePage,
      // The scope is what a navigator would bring: without it, the browser's focus goes to the first key.
      child: FocusScope(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.surfacePage,
          body: PageGrid(
            selectable: false,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(ArcadeSpace.s5),
                  child: Semantics(
                    container: true,
                    explicitChildNodes: true,
                    role: SemanticsRole.main,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 512),
                      child: Face(
                        look: FaceLook(
                          face: colors.surfaceCard,
                          edge: colors.borderKey,
                          radius: ArcadeRadius.md,
                          shadows: [CssShadow.slab(ArcadeDepth.lg, colors.surfaceWell)],
                        ),
                        padding: const EdgeInsets.all(ArcadeSpace.s5),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FocusTarget(
                              node: _heading,
                              child: Heading(widget.title, look: HeadingLook.h1, level: 1, id: 'page'),
                            ),
                            for (final words in widget.words) ...[
                              const SizedBox(height: ArcadeSpace.s4),
                              ArcadeText(words, style: context.type.body),
                            ],
                            const SizedBox(height: ArcadeSpace.s5),
                            if (narrow)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: ArcadeSpace.s4,
                                children: widget.keys,
                              )
                            else
                              Wrap(spacing: ArcadeSpace.s4, runSpacing: ArcadeSpace.s4, children: widget.keys),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
