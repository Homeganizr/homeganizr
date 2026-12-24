import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/design.dart';
import 'sheet_basics.dart';
import 'sheet_extras.dart';
import 'sheet_parts.dart';
import 'sheet_rows.dart';

/// Shows every shared widget in each of its states. The first groups are those of the React app's sheet, in the same
/// order and with the same words. The groups after them show what that sheet does not have.
///
/// It needs no server and no sign-in. Its words are in English only and stay in the code.
class ComponentsScreen extends StatefulWidget {
  const ComponentsScreen({super.key});

  @override
  State<ComponentsScreen> createState() => _ComponentsScreenState();
}

class _ComponentsScreenState extends State<ComponentsScreen> {
  final _scroll = ScrollController();
  final _anchors = <String, GlobalKey>{};
  final _bodyKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(String id) {
    final target = _anchors[id]?.currentContext?.findRenderObject();
    final body = _bodyKey.currentContext?.findRenderObject();
    if (target is! RenderBox || body is! RenderBox) return;
    final top = target.localToGlobal(Offset.zero, ancestor: body).dy;
    _scroll.jumpTo((top - 20).clamp(0, _scroll.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final wide = context.isWide;
    final side = wide ? 32.0 : 16.0;
    final page = context.windowWidth - safe.horizontal;
    final doc = page.clamp(0, 1180) - side * 2;
    final main = context.isComputer ? doc - 256 : doc;
    final specs = <Spec>[...basicSpecs(context, main), ...rowSpecs(context), ...extraSpecs(context)];

    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, spec) in specs.indexed)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : ArcadeSpace.s7),
            child: KeyedSubtree(key: _anchors.putIfAbsent(spec.id, GlobalKey.new), child: spec),
          ),
      ],
    );

    return Scaffold(
      body: PageGrid(
        child: PrimaryScrollController(
          controller: _scroll,
          child: SingleChildScrollView(
            primary: true,
            child: Center(
              child: Container(
                key: _bodyKey,
                constraints: const BoxConstraints(maxWidth: 1180),
                padding:
                    (wide ? const EdgeInsets.fromLTRB(32, 32, 32, 96) : const EdgeInsets.fromLTRB(16, 24, 16, 80)) +
                    safe,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Top(),
                    if (context.isComputer)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 56,
                        children: [
                          SizedBox(
                            width: 200,
                            child: _Sticky(
                              controller: _scroll,
                              top: 28,
                              child: FocusTraversalGroup(
                                child: _Contents(specs: specs, onGo: _goTo),
                              ),
                            ),
                          ),
                          Expanded(child: FocusTraversalGroup(child: list)),
                        ],
                      )
                    else
                      list,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Top extends StatelessWidget {
  const _Top();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: ArcadeSpace.s6),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 20,
      runSpacing: 14,
      children: [
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The React page sets the logo in a line of its body text, which is taller.
            SizedBox(
              height: 24,
              child: Align(alignment: Alignment(0, 0.4), widthFactor: 1, child: Logo()),
            ),
            SizedBox(height: 10),
            SmallLabel('Component sheet · direction arcade', tint: Tint.yellow, headingLevel: 1),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.sm),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              // The screens do not exist yet: the keys press and lead nowhere.
              for (final (id, label) in const [
                ('now', 'Now'),
                ('upcoming', 'Upcoming'),
                ('tasks', 'All tasks'),
                ('editor', 'Editor'),
                ('house', 'House'),
                ('signin', 'Sign in'),
              ])
                ArcadeButton(id: 'sheet.$id', label: label, size: ButtonSize.sm, onPressed: () {}),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The list of the parts, beside them on a computer.
class _Contents extends StatelessWidget {
  const _Contents({required this.specs, required this.onGo});

  final List<Spec> specs;
  final ValueChanged<String> onGo;

  static const _short = {
    'check': 'Complete control',
    'seg': 'Segmented',
    'cards': 'Option cards',
    'fields': 'Input and select',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        const SmallLabel('On this page'),
        for (final spec in specs)
          Pressable(
            onPressed: () => onGo(spec.id),
            keys: PressKeys.link,
            semantics: (onTap) =>
                SemanticsProperties(identifier: 'link.sheet.${spec.id}', label: spec.title, link: true, onTap: onTap),
            builder: (context, state) => LinkRing(
              focused: state.focused,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(width: 2, color: state.hovered ? colors.stateLit : colors.borderLine),
                  ),
                ),
                child: ArcadeText(
                  _short[spec.id] ?? spec.title,
                  style: context.type.bodyStrong.copyWith(color: state.hovered ? colors.stateLit : colors.textDim),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Stays [top] from the top of the window while the page scrolls (`position: sticky`).
class _Sticky extends StatelessWidget {
  const _Sticky({required this.controller, required this.top, required this.child});

  final ScrollController controller;
  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final box = context.findRenderObject();
      final scroll = Scrollable.maybeOf(context)?.context.findRenderObject();
      var by = 0.0;
      if (controller.hasClients && box is RenderBox && box.hasSize && scroll is RenderBox) {
        final now = box.localToGlobal(Offset.zero, ancestor: scroll).dy;
        by = (top - now).clamp(0, double.infinity);
      }
      return Transform.translate(offset: Offset(0, by), child: child);
    },
    child: child,
  );
}
