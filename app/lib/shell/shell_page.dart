import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../core/l10n/l10n.dart';
import '../design/design.dart';
import 'demo_note.dart';
import 'menu.dart';
import 'notes/new_version_slot.dart';
import 'notes/picture_slot.dart';
import 'notes/sign_out_slot.dart';
import 'notes/update_slot.dart';
import 'shell_part.dart';
import 'system_back.dart';

/// A screen of a member inside the app's frame. Every screen behind the gate is one.
///
/// From 1000px the menu is a rail on the left. Below, there is a bar at the top, which scrolls away with the page, and
/// the menu is a bar at the bottom. The order of the Tab key and of a screen reader is the same in both: the skip link,
/// the head of the frame, the page, the menu.
class ShellPage extends StatefulWidget {
  const ShellPage({
    super.key,
    this.menuOnPhone = true,
    this.formKeys,
    this.controller,
    this.here,
    this.onBack,
    required this.child,
  }) : assert(formKeys == null || !menuOnPhone, 'The keys of a form take the place of the menu.');

  /// False for a form (a task, an item): on a phone its own keys take the place of the menu.
  final bool menuOnPhone;

  /// The keys of a form, usually [FormKeys]. Below 1000px they are pinned to the foot of the window, above the on-screen
  /// keyboard, and what takes the focus scrolls clear of them. On a computer they are not shown here: the screen puts the
  /// same widget in its page.
  final Widget? formKeys;

  /// The scroll of the page.
  final ScrollController? controller;

  /// The address that is open, for a page that has no route: the not-found screen.
  final Uri? here;

  /// What the back key on the screen does, for the system's own way back ([SystemBack]). Null on a main screen: the
  /// system leaves the app.
  final VoidCallback? onBack;
  final Widget child;

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  static const double _roomForKeys = 340;

  final _content = FocusNode(debugLabel: 'content of the page', skipTraversal: true);
  final _contentKey = GlobalKey();

  /// A window that turns gets the other layout. These two keep the place in the page, and what its widgets hold.
  final _pageKey = GlobalKey();
  final _childKey = GlobalKey();
  ScrollController? _ownScroll;
  ScrollController get _scroll => widget.controller ?? (_ownScroll ??= ScrollController());

  @override
  void dispose() {
    _content.dispose();
    _ownScroll?.dispose();
    super.dispose();
  }

  /// The wheel over the rail moves the page, as in a browser.
  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_scroll.hasClients) _scroll.position.pointerScroll(event.scrollDelta.dy);
    });
  }

  void _skip() {
    _content.requestFocus();
    _contentKey.currentContext?.findRenderObject()?.showOnScreen();
  }

  @override
  Widget build(BuildContext context) {
    final here = widget.here ?? GoRouterState.of(context).uri;
    final computer = context.isComputer;
    final safe = MediaQuery.paddingOf(context);
    final bar = !computer && widget.menuOnPhone;
    // In a low window (a phone on its side with its keyboard, or a very large text) pinned keys would take the room of the
    // form. They then stand at its end.
    final window = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    final growth = MediaQuery.textScalerOf(context).scale(ArcadeType.fsBody) / ArcadeType.fsBody;
    final canPin = window >= _roomForKeys * growth.clamp(1, 2);
    final keys = computer ? null : widget.formKeys;
    final pinned = canPin ? keys : null;

    final child = KeyedSubtree(key: _childKey, child: widget.child);
    final content = keys == null
        ? child
        : KeepClear(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                child,
                if (!canPin) Padding(padding: const EdgeInsets.only(top: 22), child: keys),
              ],
            ),
          );

    final page = ShellPart(
      order: 2,
      role: SemanticsRole.main,
      focusNode: _content,
      child: KeyedSubtree(
        key: _contentKey,
        child: Padding(
          padding: computer
              ? const EdgeInsets.fromLTRB(48, 44, 48, 72)
              : EdgeInsets.fromLTRB(
                  context.isWide ? 32 : 16,
                  22,
                  context.isWide ? 32 : 16,
                  bar || keys != null ? 36 : 120,
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DemoBanner(),
              const NewVersionSlot(),
              const UpdateSlot(),
              const SignOutSlot(),
              const PictureSlot(),
              content,
            ],
          ),
        ),
      ),
    );

    return SystemBack(
      onBack: widget.onBack,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Scaffold(
          bottomNavigationBar: bar
              ? ShellPart(
                  order: 3,
                  role: SemanticsRole.navigation,
                  child: MenuBar(here: here),
                )
              : null,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (computer) ...[
                // Between the head of the frame and the menu, which are both in the rail.
                _InReadingOrder(
                  order: 2,
                  child: PageScroll(
                    key: _pageKey,
                    controller: _scroll,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        ArcadeLayout.railWidth + safe.left,
                        safe.top,
                        safe.right,
                        safe.bottom,
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: page),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: Listener(
                    onPointerSignal: _onWheel,
                    child: MenuRail(here: here),
                  ),
                ),
              ] else
                Column(
                  children: [
                    // The page does not scroll behind the clock of a phone.
                    SizedBox(
                      width: double.infinity,
                      height: safe.top,
                      child: ColoredBox(color: context.colors.surfaceCard),
                    ),
                    Expanded(
                      child: _InReadingOrder(
                        order: 1,
                        child: PageScroll(
                          key: _pageKey,
                          controller: _scroll,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ShellPart(order: 1, child: MenuTop(here: here)),
                              Padding(
                                padding: EdgeInsets.only(
                                  left: safe.left,
                                  right: safe.right,
                                  bottom: bar || pinned != null ? 0 : safe.bottom,
                                ),
                                child: page,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // They belong to the page: after its content, before a menu.
                    // Not the Scaffold's own bar, which stays under the on-screen keyboard.
                    if (pinned != null) ShellPart(order: 2.5, child: _PinnedKeys(child: pinned)),
                  ],
                ),
              Positioned(
                left: ArcadeSpace.s2 + safe.left,
                top: ArcadeSpace.s2 + safe.top,
                child: ShellPart(
                  order: 0,
                  child: _SkipLink(page: here, onPressed: _skip),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The place of a scrolling page among the parts of the frame. A page that scrolls is a node of its own for a screen
/// reader, around the [ShellPart]s in it, and a node without a place is sorted by where it lies on the screen.
class _InReadingOrder extends StatelessWidget {
  const _InReadingOrder({required this.order, required this.child});

  final double order;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child);
}

/// The foot of a phone's window, with the keys of a form.
class _PinnedKeys extends StatelessWidget {
  const _PinnedKeys({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final safe = MediaQuery.paddingOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        border: Border(top: BorderSide(color: colors.borderLine, width: 2)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 20, 16) + safe.copyWith(top: 0),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// The first stop of the Tab key. It stands above the window and comes in while it has the focus.
class _SkipLink extends StatefulWidget {
  const _SkipLink({required this.page, required this.onPressed});

  /// The address that is open.
  final Uri page;
  final VoidCallback onPressed;

  @override
  State<_SkipLink> createState() => _SkipLinkState();
}

class _SkipLinkState extends State<_SkipLink> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.shellSkipLink;
    final colors = context.colors;
    return Transform.translate(
      // Its last pixel stays inside, unseen: what lies outside the window does not exist for a screen reader.
      offset: Offset(0, _focused ? 0 : 1 - ArcadeSpace.s2 - MediaQuery.paddingOf(context).top),
      child: FractionalTranslation(
        translation: Offset(0, _focused ? 0 : -1),
        child: Opacity(
          opacity: _focused ? 1 : 0,
          alwaysIncludeSemantics: true,
          child: Pressable(
            onPressed: widget.onPressed,
            keys: PressKeys.link,
            onFocusChange: (focused) => setState(() => _focused = focused),
            semantics: (onTap) => SemanticsProperties(
              identifier: 'link.skip',
              label: label,
              link: true,
              // An `a` without an address is no link by the rules of HTML. Chromium only guesses that it is one.
              linkUrl: widget.page.replace(fragment: 'main'),
              onTap: onTap,
            ),
            builder: (context, state) => Face(
              look: FaceLook(face: colors.surfaceKey, edge: colors.borderKey),
              ringed: state.focused,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: ArcadeText(
                label.toUpperCase(),
                style: context.type.pixel(12, height: 1.5, spacing: 0, color: colors.textStrong),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
