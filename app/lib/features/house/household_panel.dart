import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'agent_limits.dart';
import 'parts/keep_focus.dart';
import 'time_zones.dart';

/// "Household": what belongs to the household as a whole. The owner has the controls; every other member reads the same
/// facts in words.
class HouseholdPanel extends StatelessWidget {
  const HouseholdPanel({super.key, required this.number});

  final int number;

  @override
  Widget build(BuildContext context) => Panel(
    id: 'household',
    number: number,
    title: context.l10n.householdTitle,
    child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_TimeZoneSection(), AgentLimits()]),
  );
}

/// The time zone in one line and, for the owner, "Change", which opens a picker under it.
class _TimeZoneSection extends ConsumerStatefulWidget {
  const _TimeZoneSection();

  @override
  ConsumerState<_TimeZoneSection> createState() => _TimeZoneSectionState();
}

class _TimeZoneSectionState extends ConsumerState<_TimeZoneSection> {
  final _place = FocusPlace.placeNode('time zone');
  final _change = FocusNode(debugLabel: 'change the time zone');
  final _select = FocusNode(debugLabel: 'time zones');

  /// The zone in the open picker, or null while it is closed.
  String? _chosen;

  @override
  void dispose() {
    _place.dispose();
    _change.dispose();
    _select.dispose();
    super.dispose();
  }

  void _open(String current) {
    setState(() => _chosen = current);
    moveKeyboard(_select, scope: _place);
  }

  void _close() {
    setState(() => _chosen = null);
    moveKeyboard(_change, scope: _place);
  }

  void _save(String current) {
    // The household has this zone already: nothing to ask.
    if (_chosen == current) _close();
    // Another zone asks first and is then saved. The save is not built yet.
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape || _chosen == null) {
      return KeyEventResult.ignored;
    }
    _close();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    if (me == null) return const SizedBox.shrink();
    final texts = context.l10n;
    final current = canonicalTimeZone(me.household.timeZone);
    final city = zoneCity(current);
    final chosen = _chosen;
    return FocusPlace(
      node: _place,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ArcadeSpace.s3,
        children: [
          TimeZoneRow(
            // The city ends the line in every language.
            TextSpan(children: richText(texts.householdZoneLine(zone: ''), const {})).toPlainText().trimRight(),
            strong: city,
            action: me.member.owner
                ? ArcadeButton(
                    id: 'time-zone.change',
                    label: texts.screensCreateZoneChange,
                    semanticLabel: texts.screensCreateZoneChangeName,
                    size: ButtonSize.sm,
                    tallTarget: true,
                    focusNode: _change,
                    expanded: chosen != null,
                    onPressed: () => chosen == null ? _open(current) : _close(),
                  )
                : null,
          ),
          if (me.member.owner && chosen != null)
            Focus(
              canRequestFocus: false,
              skipTraversal: true,
              includeSemantics: false,
              onKeyEvent: _onKey,
              child: TimeZonePicker(
                label: texts.screensCreateZoneLabel,
                zones: timeZoneChoices(chosen),
                value: chosen,
                focusNode: _select,
                onChanged: (zone) => setState(() => _chosen = zone),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                    child: Wrap(
                      spacing: ArcadeSpace.s3,
                      runSpacing: ArcadeSpace.s3,
                      children: [
                        ArcadeButton(
                          id: 'time-zone.save',
                          label: texts.householdSaveKey,
                          variant: ButtonVariant.primary,
                          size: ButtonSize.sm,
                          onPressed: () => _save(current),
                        ),
                        ArcadeButton(
                          id: 'time-zone.cancel',
                          label: texts.householdCancelKey,
                          size: ButtonSize.sm,
                          onPressed: _close,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
