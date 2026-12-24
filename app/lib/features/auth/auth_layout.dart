import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/design.dart';
import 'auth_stage.dart';

/// The stage and the panel of the screens that a person sees before they are signed in. The panel is under the stage,
/// and from 1000px beside it.
class AuthLayout extends StatelessWidget {
  const AuthLayout({super.key, required this.children});

  /// What the panel holds, from top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isComputer = context.isComputer;
    final isWide = context.isWide;
    // On the computer at least 420px, and otherwise 1.2 parts for the stage and 1 for the panel.
    final width = isComputer ? math.max(420.0, context.windowWidth / 2.2) : context.windowWidth;
    final widest = isComputer ? 520.0 : 460.0;
    final margin = math.max(0.0, (width - widest) / 2);
    final panel = Align(
      alignment: isComputer ? Alignment.center : Alignment.topCenter,
      child: Padding(
        // A widest size as padding, not as a constraint: the page below asks for the height at the full width.
        padding: isComputer
            ? EdgeInsets.symmetric(horizontal: margin + 56, vertical: 48)
            : EdgeInsets.fromLTRB(
                margin + 20,
                isWide ? 30 : 14,
                margin + 20,
                (isWide ? 44 : 32) + MediaQuery.paddingOf(context).bottom,
              ),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          role: SemanticsRole.main,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
    return Scaffold(
      // The page is as tall as the window, however little it holds.
      body: SizedBox.expand(
        child: PageScroll(
          child: isComputer
              ? ConstrainedBox(
                  constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Expanded(child: AuthStage()),
                        SizedBox(width: width, child: panel),
                      ],
                    ),
                  ),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const AuthStage(), panel]),
        ),
      ),
    );
  }
}
