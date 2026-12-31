import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device/time_zones.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_health.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/demo_note.dart';
import '../../shell/shell.dart';
import 'agent_limits.dart';
import 'settings_writes.dart';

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

  /// Why the last save was refused.
  String? _problem;

  @override
  void dispose() {
    _place.dispose();
    _change.dispose();
    _select.dispose();
    super.dispose();
  }

  void _open(String current) {
    setState(() {
      _chosen = current;
      _problem = null;
    });
    moveKeyboard(_select, scope: _place);
  }

  void _close() {
    setState(() {
      _chosen = null;
      _problem = null;
    });
    moveKeyboard(_change, scope: _place);
  }

  Future<void> _save(String current) async {
    final zone = _chosen!;
    setState(() => _problem = null);
    // The household has this zone already: nothing to ask.
    if (zone == current) return _close();
    final texts = context.l10n;
    final city = zoneCity(zone);
    // Not `confirmWrite`: a refusal closes this dialog and stands beside the picker, where another zone can be chosen.
    Outcome<Object?>? outcome;
    await showConfirmation(
      context,
      id: 'time-zone',
      barLabel: texts.householdConfirmBar,
      title: texts.householdConfirmTitle(zone: city),
      text: texts.householdConfirmText(zone: city),
      keepLabel: texts.householdKeepKey(zone: zoneCity(current)),
      confirmLabel: texts.householdConfirmKey,
      confirmLook: ButtonVariant.primary,
      onConfirm: () async => outcome = await ref.read(settingsWritesProvider).timeZone(zone),
      errorText: (_) => texts.householdNoteFailed,
    );
    if (!mounted) return;
    switch (outcome) {
      case Done():
        announce(context.l10n.householdChanged(zone: city));
        _close();
      case Refused(:final words):
        setState(() => _problem = words ?? context.l10n.householdNoteFailed);
      case null:
        // The dialog's "Keep": the choice is dropped, and the picker shows the zone in use.
        if (_chosen != null) {
          setState(() => _chosen = currentZoneName(ref.read(meProvider)?.household.timeZone ?? current));
        }
      case Dropped():
    }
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
    final current = currentZoneName(me.household.timeZone);
    final city = zoneCity(current);
    final chosen = _chosen;
    final isPublic = ref.watch(isPublicDemoProvider);
    final canChange = me.member.owner && !isPublic;
    return FocusPlace(
      node: _place,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TimeZoneRow(
            // The city ends the line in every language.
            plainText(texts.householdZoneLine(zone: '')).trimRight(),
            strong: city,
            action: canChange
                ? ArcadeButton(
                    id: 'time-zone.change',
                    label: texts.screensSetupZoneChange,
                    semanticLabel: texts.screensSetupZoneChangeName,
                    size: ButtonSize.sm,
                    tallTarget: true,
                    focusNode: _change,
                    expanded: chosen != null,
                    onPressed: () => chosen == null ? _open(current) : _close(),
                  )
                : null,
          ),
          if (me.member.owner && isPublic)
            const Padding(
              padding: EdgeInsets.only(top: ArcadeSpace.s2),
              child: DemoNote('time-zone'),
            ),
          if (canChange && chosen != null) ...[
            const SizedBox(height: ArcadeSpace.s3),
            Focus(
              canRequestFocus: false,
              skipTraversal: true,
              includeSemantics: false,
              onKeyEvent: _onKey,
              child: TimeZonePicker(
                label: texts.screensSetupZoneLabel,
                searchLabel: texts.screensSetupZoneSearch,
                noMatch: texts.screensSetupZoneNoMatch,
                matches: zoneMatches,
                zones: ref.watch(deviceTimeZonesProvider).choices(chosen),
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
                          onPressed: () => unawaited(_save(current)),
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
          const SizedBox(height: ArcadeSpace.s3),
          NoteRegion(
            id: 'time-zone',
            child: _problem == null ? null : Note(_problem!, look: NoteLook.field),
          ),
        ],
      ),
    );
  }
}
