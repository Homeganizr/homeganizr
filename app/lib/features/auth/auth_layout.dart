import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'auth_stage.dart';

/// The room between the parts of a signed-out screen. On a phone, and on the computer for the compact ones, it is less,
/// so that the form fits on the first screen.
class AuthGaps {
  AuthGaps._(BuildContext context, {required bool compact})
    : panel = _pick(context, compact, compactPhone: 16, phone: 14, wide: 30, computer: 48, compactComputer: 20),
      heading = _pick(context, compact, compactPhone: 0, phone: 5, wide: 10, computer: 10, compactComputer: 6),
      intro = _pick(context, compact, compactPhone: 8, phone: 5, wide: 12, computer: 12, compactComputer: 8),
      aside = _pick(context, compact, compactPhone: 12, phone: 12, wide: 16, computer: 16, compactComputer: 12),
      form = _pick(context, compact, compactPhone: 16, phone: 14, wide: 22, computer: 22, compactComputer: 14),
      field = _pick(context, compact, compactPhone: 14, phone: 12, wide: 18, computer: 18, compactComputer: 12),
      start = _pick(context, compact, compactPhone: 20, phone: 14, wide: 24, computer: 24, compactComputer: 18),
      press = _pick(context, compact, compactPhone: 10, phone: 6, wide: 10, computer: 10, compactComputer: 10);

  /// Those of the sign-in screen.
  AuthGaps.sunset(BuildContext context) : this._(context, compact: false);

  /// Those of every other signed-out screen.
  AuthGaps.compact(BuildContext context) : this._(context, compact: true);

  /// Above the panel.
  final double panel;

  /// Between the small label and the heading.
  final double heading;

  /// Above the line under the heading.
  final double intro;

  /// Above a dashed box.
  final double aside;

  /// Above the form, and above its note.
  final double form;

  /// Between two fields, and between the note and the first field.
  final double field;

  /// Between the last field and the main key, with its "Press start".
  final double start;

  /// Between "Press start" and the key.
  final double press;

  static double _pick(
    BuildContext context,
    bool compact, {
    required double compactPhone,
    required double phone,
    required double wide,
    required double computer,
    required double compactComputer,
  }) {
    if (context.isComputer) return compact ? compactComputer : computer;
    if (context.isWide) return wide;
    return compact ? compactPhone : phone;
  }
}

/// The stage and the panel of the screens that a person sees before they are signed in. The panel is under the stage,
/// and from 1000px beside it.
///
/// It draws the heading, which takes the focus when the screen arrives (see [focusOnOpen]), and the skip link to it.
/// [children] come below: put the rooms of [AuthGaps] between them.
class AuthLayout extends StatefulWidget {
  const AuthLayout({
    super.key,
    this.id = 'page',
    this.compact = true,
    this.focusOnOpen = true,
    required this.title,
    this.heading,
    this.look = HeadingLook.h2,
    this.kicker,
    this.intro,
    this.strongIntro = false,
    this.onBack,
    required this.children,
  });

  /// Which screen this is, when one address shows several in turn (the form, then "Check your inbox"). With another
  /// [id] the heading takes the focus again.
  final String id;

  /// On a phone, a strip in place of the sunset. For every screen but sign-in.
  final bool compact;

  /// The heading takes the focus also when the app opens on this screen. Not at sign-in: a visitor would first see the
  /// ring around the heading, and a browser reads the title of a document that opens by itself.
  final bool focusOnOpen;

  /// The name of the screen, in the title of the document.
  final String title;

  /// The words of the heading, when they are not the [title].
  final String? heading;

  /// On a phone the heading is always an h2.
  final HeadingLook look;

  /// The small yellow label over the heading. A phone has no room for it.
  final String? kicker;

  /// The line under the heading.
  final String? intro;

  /// The [intro] is the message of the screen: it is not dim.
  final bool strongIntro;

  /// What the link back does, for the system's own way back ([SystemBack]). Null: the system leaves the app.
  final VoidCallback? onBack;

  /// What the panel holds under the heading, from top to bottom.
  final List<Widget> children;

  @override
  State<AuthLayout> createState() => _AuthLayoutState();
}

class _AuthLayoutState extends State<AuthLayout> {
  var _heading = GlobalKey<_ArrivalState>();

  /// A window that turns gets the other layout, and the panel keeps what its fields hold.
  final _panel = GlobalKey();

  @override
  void didUpdateWidget(AuthLayout old) {
    super.didUpdateWidget(old);
    // With the same key, the heading of the last screen would move here and not arrive.
    if (old.id != widget.id) _heading = GlobalKey();
  }

  @override
  Widget build(BuildContext context) {
    final isComputer = context.isComputer;
    final isWide = context.isWide;
    final gaps = widget.compact ? AuthGaps.compact(context) : AuthGaps.sunset(context);
    // On the computer at least 420px, and otherwise 1.2 parts for the stage and 1 for the panel. An even number, so that
    // the margin is whole and the edges of the keys are sharp.
    final width = isComputer ? math.max(420.0, 2 * (context.windowWidth / 4.4).roundToDouble()) : context.windowWidth;
    final widest = isComputer ? 520.0 : 460.0;
    final margin = math.max(0.0, (width - widest) / 2);
    final stage = AuthStage(compact: widget.compact);
    final panel = Align(
      key: _panel,
      alignment: isComputer ? Alignment.center : Alignment.topCenter,
      child: Padding(
        // A widest size as padding, not as a constraint: the page below asks for the height at the full width.
        padding: isComputer
            ? EdgeInsets.symmetric(horizontal: margin + 56, vertical: gaps.panel)
            : EdgeInsets.fromLTRB(
                margin + 20,
                gaps.panel,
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
            children: [
              if (widget.kicker case final kicker? when isWide) SmallLabel(kicker, tint: Tint.yellow),
              if (widget.kicker != null) SizedBox(height: gaps.heading),
              ScreenHeading(
                key: ValueKey(widget.id),
                title: widget.title,
                child: _Arrival(
                  key: _heading,
                  atOnce: widget.focusOnOpen,
                  child: Heading(
                    widget.heading ?? widget.title,
                    look: isWide ? widget.look : HeadingLook.h2,
                    level: 1,
                    id: 'page',
                  ),
                ),
              ),
              if (widget.intro case final intro?) ...[
                SizedBox(height: gaps.intro),
                ArcadeText(intro, style: widget.strongIntro ? context.type.body : context.type.bodyDim),
              ],
              ...widget.children,
            ],
          ),
        ),
      ),
    );
    return SystemBack(
      onBack: widget.onBack,
      child: Scaffold(
        body: Stack(
          // The page is as tall as the window, however little it holds.
          fit: StackFit.expand,
          children: [
            PageScroll(
              child: isComputer
                  ? ConstrainedBox(
                      constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: stage),
                            SizedBox(width: width, child: panel),
                          ],
                        ),
                      ),
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [stage, panel]),
            ),
            Positioned(
              left: 12,
              top: 12 + MediaQuery.paddingOf(context).top,
              child: _SkipLink(onPressed: () => _heading.currentState?.takeFocus()),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gives the focus to the [ScreenHeading] around it when it arrives. The app does so on a change of address; these
/// screens also want it when the app opens on them, and when one takes the place of another at the same address.
class _Arrival extends StatefulWidget {
  const _Arrival({super.key, required this.atOnce, required this.child});

  final bool atOnce;
  final Widget child;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival> {
  @override
  void initState() {
    super.initState();
    if (!widget.atOnce) return;
    // After the page, which takes the focus when no control has it.
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(takeFocus));
  }

  void takeFocus() {
    if (!mounted) return;
    Focus.of(context).requestFocus();
    context.findRenderObject()?.showOnScreen();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The first stop of the Tab key. It is seen only while it has the focus.
class _SkipLink extends StatefulWidget {
  const _SkipLink({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_SkipLink> createState() => _SkipLinkState();
}

class _SkipLinkState extends State<_SkipLink> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.shellSkipLink;
    final color = context.colors.stateLit;
    return Transform.translate(
      // Out of the window but for its last pixel, unseen: what lies outside does not exist for a screen reader.
      offset: Offset(0, _focused ? 0 : 1 - 12 - MediaQuery.paddingOf(context).top),
      child: FractionalTranslation(
        translation: Offset(0, _focused ? 0 : -1),
        child: Opacity(
          opacity: _focused ? 1 : 0,
          alwaysIncludeSemantics: true,
          child: Pressable(
            onPressed: widget.onPressed,
            keys: PressKeys.link,
            onFocusChange: (focused) => setState(() => _focused = focused),
            semantics: (onTap) => SemanticsProperties(identifier: 'link.skip', label: label, link: true, onTap: onTap),
            builder: (context, state) => Face(
              look: FaceLook(face: context.colors.surfaceWell, edge: context.colors.none, edgeWidth: 0, radius: 0),
              ringed: state.focused,
              padding: const EdgeInsets.all(8),
              child: ArcadeText(
                label,
                style: context.type.body.copyWith(color: color),
                rule: TextRule(color, fromBaseline: 0.12, width: 1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
