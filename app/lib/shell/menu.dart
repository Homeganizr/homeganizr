import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/household/member_color.dart';
import '../core/l10n/l10n.dart';
import '../core/session/session.dart';
import '../design/design.dart';
import 'places.dart';
import 'shell_part.dart';
import 'sign_out.dart';

/// The menu of a phone: four keys and the magenta one that adds a task. House is in [MenuTop].
class MenuBar extends StatelessWidget {
  const MenuBar({super.key, required this.here});

  /// The address of the screen that is open.
  final Uri here;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.l10n;
    final safe = MediaQuery.paddingOf(context);
    final narrow = context.windowWidth < ArcadeBreakpoints.narrow;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        border: Border(top: BorderSide(color: colors.borderLine, width: 2)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(narrow ? 5 : 8, 12, narrow ? 9 : 12, 14) + safe.copyWith(top: 0),
        child: Row(
          spacing: narrow ? 5 : 6,
          children: [
            for (final place in ShellPlace.values)
              if (place != ShellPlace.house) Expanded(child: _PlaceKey(place, here: here)),
            SizedBox(
              width: narrow ? 48 : 56,
              child: NavKey(
                id: 'add',
                icon: ArcadeIcons.add,
                label: texts.shellNavAdd,
                semanticLabel: texts.shellAddTask,
                url: newTaskPath,
                add: true,
                onPressed: () => goToNewTask(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceKey extends StatelessWidget {
  const _PlaceKey(this.place, {required this.here, this.look = NavKeyLook.bar});

  final ShellPlace place;
  final Uri here;
  final NavKeyLook look;

  @override
  Widget build(BuildContext context) {
    final address = place.addressFrom(here);
    return NavKey(
      id: place.name,
      icon: place.icon,
      label: place.label(context.l10n),
      url: address,
      look: look,
      current: place.holds(here),
      onPressed: () => context.go(address),
    );
  }
}

/// The bar at the top of a phone's page: the name of the app, House, and whose session it is.
class MenuTop extends ConsumerWidget {
  const MenuTop({super.key, required this.here});

  final Uri here;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final safe = MediaQuery.paddingOf(context);
    final tight = context.windowWidth < 360;
    final gap = tight ? ArcadeSpace.s2 : ArcadeSpace.s3;
    final side = tight ? ArcadeSpace.s3 : ArcadeSpace.s4;
    const house = ShellPlace.house;
    final me = ref.watch(meProvider);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        border: Border(bottom: BorderSide(color: colors.borderLine, width: 2)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(side + safe.left, 14, side + safe.right, 16),
        child: Row(
          spacing: gap,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _LogoLink(here: here, size: 20),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.sm),
              child: ArcadeButton.link(
                id: 'nav.house',
                label: house.label(context.l10n),
                icon: house.icon,
                size: ButtonSize.sm,
                url: house.path,
                current: house.holds(here),
                onPressed: () => context.go(house.path),
              ),
            ),
            if (me != null)
              Semantics(
                container: true,
                label: context.l10n.shellSignedInAs(name: me.member.name),
                child: MemberMark(me.member.name, color: me.member.colour.mark, size: 32),
              ),
          ],
        ),
      ),
    );
  }
}

/// The menu of a computer, all the way down the left side.
class MenuRail extends ConsumerWidget {
  const MenuRail({super.key, required this.here});

  final Uri here;

  /// Below this height the floor would lie over the member and the keys.
  static const double _roomForFloor = 600;

  /// The line on its right. The keys are placed from the edge of the rail, not from this line.
  static const double _line = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final safe = MediaQuery.paddingOf(context);
    final me = ref.watch(meProvider);
    final height = MediaQuery.sizeOf(context).height;
    return Container(
      width: ArcadeLayout.railWidth + safe.left,
      padding: EdgeInsets.only(left: safe.left, top: safe.top),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        border: Border(
          right: BorderSide(color: colors.borderLine, width: _line),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) => _RailScroll(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 28, 24, ArcadeSpace.s6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ShellPart(order: 1, child: _LogoLink(here: here, size: 22)),
                      ),
                    ),
                    ShellPart(
                      order: 3,
                      role: SemanticsRole.navigation,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 20, right: 20 + ArcadeDepth.md - _line),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            for (final place in ShellPlace.values) _PlaceKey(place, here: here, look: NavKeyLook.rail),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: ArcadeSpace.s6),
                    if (me != null)
                      ShellPart(
                        order: 1.5,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: _Who(name: me.member.name, color: me.member.colour.mark),
                        ),
                      ),
                    SizedBox(height: ArcadeSpace.s6 + safe.bottom),
                    if (height >= _roomForFloor) SynthwaveFloor(fade: colors.surfaceCard),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrolls the rail in a low window. It makes no node of its own for a screen reader, as `SingleChildScrollView` would:
/// the head and the menu then stand beside the page, which is read between them.
class _RailScroll extends StatelessWidget {
  const _RailScroll({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scrollable(
    excludeFromSemantics: true,
    viewportBuilder: (context, offset) => Viewport(
      offset: offset,
      slivers: [SliverToBoxAdapter(child: child)],
    ),
  );
}

class _LogoLink extends StatelessWidget {
  const _LogoLink({required this.here, required this.size});

  final Uri here;
  final double size;

  @override
  Widget build(BuildContext context) {
    final address = ShellPlace.now.addressFrom(here);
    return Pressable(
      onPressed: () => context.go(address),
      keys: PressKeys.link,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.logo',
        label: context.l10n.shellLogoLink,
        link: true,
        linkUrl: Uri.parse(address),
        onTap: onTap,
      ),
      builder: (context, state) => LinkRing(
        focused: state.focused,
        child: Logo(size: size),
      ),
    );
  }
}

/// Whose session it is, and "Sign out".
class _Who extends ConsumerWidget {
  const _Who({required this.name, required this.color});

  final String name;
  final MemberColor color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    final signOut = context.l10n.shellSignOut;
    return Row(
      spacing: 10,
      children: [
        MemberMark(name, color: color, size: 32),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                label: context.l10n.shellSignedInAs(name: name),
                // One line: a long name ends in an ellipsis. A screen reader gets the whole name.
                child: ExcludeSemantics(
                  child: ArcadeText(name, maxLines: 1, style: type.text(16, height: 1.25, bold: true)),
                ),
              ),
              Pressable(
                onPressed: ref.read(signOutProvider.notifier).press,
                busy: ref.watch(signOutProvider) == SignOutState.leaving,
                semantics: (onTap) => SemanticsProperties(
                  identifier: 'button.sign-out',
                  label: signOut,
                  button: true,
                  enabled: ref.watch(signOutProvider) != SignOutState.leaving,
                  onTap: onTap,
                ),
                builder: (context, state) {
                  final ink = state.hovered ? colors.stateLit : colors.textDim;
                  return LinkRing(
                    focused: state.focused,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: ArcadeText(
                        signOut,
                        style: type.text(ArcadeType.fsSmall, height: 1.25, color: ink),
                        rule: TextRule(ink, fromBaseline: 3 / ArcadeType.fsSmall, width: 1),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
