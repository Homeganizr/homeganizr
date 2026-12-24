import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';

/// A place that is deleted, unknown or of another household. The three look the same. When it goes while the member is
/// on it, nothing on the page holds the focus any more, so the way back takes it.
class PlaceGone extends StatefulWidget {
  const PlaceGone({super.key});

  @override
  State<PlaceGone> createState() => _PlaceGoneState();
}

class _PlaceGoneState extends State<PlaceGone> {
  final _back = FocusNode(debugLabel: 'back to Things');

  @override
  void initState() {
    super.initState();
    // After the control that went away has handed the focus to the page.
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(_takeFocus));
  }

  void _takeFocus() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus;
    final onAControl =
        focused != null && focused is! FocusScopeNode && !focused.skipTraversal && (focused.context?.mounted ?? false);
    if (!onAControl) _back.requestFocus();
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ArcadeSpace.s4,
      children: [
        ScreenHeading(
          title: texts.placesGone,
          child: Heading(texts.placesGone, look: HeadingLook.h1, id: 'page'),
        ),
        ArcadeButton.link(
          id: 'things',
          label: texts.placesGoneAction,
          url: '/things',
          variant: ButtonVariant.primary,
          size: ButtonSize.sm,
          focusNode: _back,
          onPressed: () => context.go('/things'),
        ),
      ],
    );
  }
}
