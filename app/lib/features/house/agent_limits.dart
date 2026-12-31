import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/form/shared_note.dart';
import '../../core/format/format.dart';
import '../../core/household/agent_limits.dart';
import '../../core/household/tool_labels.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_health.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/agent_section.dart';
import '../../shell/demo_note.dart';
import '../../shell/list_read.dart';
import '../../shell/shell.dart';
import 'agent_limit_writes.dart';

/// What the household lets agents do. The owner has the switches. Everybody else reads the same in plain words, with
/// nothing that looks like a control.
class AgentLimits extends ConsumerStatefulWidget {
  const AgentLimits({super.key});

  @override
  ConsumerState<AgentLimits> createState() => _AgentLimitsState();
}

class _AgentLimitsState extends ConsumerState<AgentLimits> {
  final _place = FocusPlace.placeNode('what agents may do');
  final _note = SharedNote();
  bool _open = false;

  @override
  void dispose() {
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return AgentSection(
      id: 'agent-limits',
      title: texts.agentsLimitsTitle,
      place: _place,
      children: [
        ListRead(
          id: 'agent-limits',
          answer: ref.watch(agentLimitsStateProvider).withChanges(ref.watch(agentLimitChangesProvider)),
          loading: texts.agentsLimitsLoading,
          failed: texts.agentsLimitsLoadFailed,
          retry: texts.agentsLimitsRetry,
          onRetry: () => ref.read(agentLimitsStateProvider.notifier).tryAgain(),
          place: _place,
          builder: (context, limits) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _limits(context, limits),
              const SizedBox(height: ArcadeSpace.s3),
              ListenableBuilder(
                listenable: _note,
                builder: (context, _) => NoteRegion(
                  id: 'agents',
                  child: _note.words == null ? null : Note(_note.words!, look: NoteLook.field),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _limits(BuildContext context, AgentSettings settings) {
    final texts = context.l10n;
    final owner = ref.watch(meProvider.select((me) => me?.member.owner ?? false));
    // In a public demo the owner reads the limits, as the others do.
    final isPublic = ref.watch(isPublicDemoProvider);
    final canChange = owner && !isPublic;
    final off = {for (final tool in settings.disabledTools) tool.value};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ArcadeSpace.s3,
      children: [
        if (canChange) ...[
          _LimitSwitch(
            id: 'agents',
            label: texts.agentsLimitsMasterSwitch,
            value: settings.enabled,
            note: _note,
            send: (on) => ref.read(agentLimitWritesProvider).switchAccess(on: on),
            onDone: (on) {
              if (mounted) announce(on ? texts.agentsLimitsAnnounceOn : texts.agentsLimitsAnnounceOff);
            },
          ),
          if (!settings.enabled) ArcadeText(texts.agentsLimitsOffLine, style: context.type.body),
        ] else ...[
          ArcadeText(settings.enabled ? texts.agentsLimitsOnLine : texts.agentsLimitsOffLine, style: context.type.body),
          ArcadeText(_inWords(texts, settings, off, owner: owner), style: context.type.body),
          if (owner) const DemoNote('agent-limits'),
        ],
        AgentKeys(
          children: [
            ArcadeButton(
              id: 'agents.tools',
              label: canChange ? texts.agentsLimitsChooseTools : texts.agentsLimitsSeeTools,
              size: ButtonSize.sm,
              expanded: _open,
              onPressed: () => setState(() => _open = !_open),
            ),
          ],
        ),
        if (_open)
          AgentToolGroups(
            children: [
              for (final group in toolGroups(texts, settings.tools))
                AgentToolGroupBox(
                  key: ValueKey(group.id),
                  name: group.name,
                  heading: !canChange,
                  children: [
                    for (final tool in group.tools)
                      canChange
                          ? Align(
                              key: ValueKey(tool.name),
                              alignment: AlignmentDirectional.centerStart,
                              child: _LimitSwitch(
                                id: 'agents.tool.${tool.name}',
                                label: toolLabel(texts, tool.name),
                                value: !off.contains(tool.name),
                                dimmed: !settings.enabled,
                                note: _note,
                                send: (on) => ref.read(agentLimitWritesProvider).switchTool(tool.name, on: on),
                                onDone: (on) {
                                  if (!mounted) return;
                                  final name = toolLabel(texts, tool.name);
                                  announce(
                                    on ? texts.agentsLimitsToolOn(tool: name) : texts.agentsLimitsToolOff(tool: name),
                                  );
                                },
                              ),
                            )
                          : _ToolLine(
                              key: ValueKey(tool.name),
                              name: toolLabel(texts, tool.name),
                              allowed: !off.contains(tool.name),
                            ),
                  ],
                ),
            ],
          ),
      ],
    );
  }

  /// "Switched off: Delete a task. Only the owner of the household changes this."
  String _inWords(AppLocalizations texts, AgentSettings settings, Set<String> off, {required bool owner}) {
    final names = [
      for (final tool in settings.tools)
        if (off.contains(tool.name)) toolLabel(texts, tool.name),
    ];
    final tools = names.isEmpty
        ? texts.agentsLimitsAllAllowed
        : texts.agentsLimitsSomeOff(tools: ref.watch(formatProvider).list(names));
    return owner ? tools : '$tools ${texts.agentsLimitsOwnerOnly}';
  }
}

/// A switch that saves at once. It is busy alone: the others can be pressed meanwhile.
class _LimitSwitch extends StatefulWidget {
  const _LimitSwitch({
    required this.id,
    required this.label,
    required this.value,
    this.dimmed = false,
    required this.note,
    required this.send,
    required this.onDone,
  });

  final String id;
  final String label;
  final bool value;
  final bool dimmed;
  final SharedNote note;
  final Future<Outcome<Object?>> Function(bool on) send;
  final ValueChanged<bool> onDone;

  @override
  State<_LimitSwitch> createState() => _LimitSwitchState();
}

class _LimitSwitchState extends State<_LimitSwitch> {
  final _saving = OnceGuard();

  @override
  void dispose() {
    _saving.dispose();
    super.dispose();
  }

  void _change(bool on) => unawaited(
    _saving.run(() async {
      final failed = context.l10n.agentsLimitsNoteFailed;
      final onDone = widget.onDone;
      final say = widget.note.start();
      switch (await widget.send(on)) {
        case Done():
          onDone(on);
        case Refused(:final words):
          say(words ?? failed);
        case Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_saving, widget.note]),
    builder: (context, _) => ArcadeToggle(
      id: widget.id,
      label: widget.label,
      value: widget.value,
      dimmed: widget.dimmed,
      busy: _saving.busy,
      hint: widget.note.words,
      onChanged: _change,
    ),
  );
}

/// A tool and whether it is allowed, for a member who cannot change it.
class _ToolLine extends StatelessWidget {
  const _ToolLine({super.key, required this.name, required this.allowed});

  final String name;
  final bool allowed;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      spacing: ArcadeSpace.s3,
      children: [
        Expanded(child: ArcadeText(name, style: context.type.body)),
        Tag(
          allowed ? context.l10n.agentsLimitsAllowedTag : context.l10n.agentsLimitsOffTag,
          tint: allowed ? TagTint.state : TagTint.dim,
        ),
      ],
    ),
  );
}
