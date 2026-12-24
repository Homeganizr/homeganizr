import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'agent_queries.dart';
import 'agent_section.dart';
import 'parts/keep_focus.dart';
import 'parts/list_read.dart';
import 'tool_labels.dart';

/// What the household lets agents do. The owner has the switches. Everybody else reads the same in plain words, with
/// nothing that looks like a control.
class AgentLimits extends ConsumerStatefulWidget {
  const AgentLimits({super.key});

  @override
  ConsumerState<AgentLimits> createState() => _AgentLimitsState();
}

class _AgentLimitsState extends ConsumerState<AgentLimits> {
  final _place = FocusPlace.placeNode('what agents may do');
  bool _open = false;

  @override
  void dispose() {
    _place.dispose();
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
          answer: ref.watch(agentLimitsStateProvider),
          loading: texts.agentsLimitsLoading,
          failed: texts.agentsLimitsLoadFailed,
          retry: texts.agentsLimitsRetry,
          onRetry: () => ref.read(agentLimitsStateProvider.notifier).tryAgain(),
          place: _place,
          builder: _limits,
        ),
      ],
    );
  }

  Widget _limits(BuildContext context, AgentSettings settings) {
    final texts = context.l10n;
    final owner = ref.watch(meProvider.select((me) => me?.member.owner ?? false));
    final off = {for (final tool in settings.disabledTools) tool.value};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ArcadeSpace.s3,
      children: [
        if (owner) ...[
          ArcadeToggle(id: 'agents', label: texts.agentsLimitsMasterSwitch, value: settings.enabled, onChanged: (_) {}),
          if (!settings.enabled) ArcadeText(texts.agentsLimitsOffLine, style: context.type.body),
        ] else ...[
          ArcadeText(settings.enabled ? texts.agentsLimitsOnLine : texts.agentsLimitsOffLine, style: context.type.body),
          ArcadeText(_inWords(texts, settings, off), style: context.type.body),
        ],
        AgentKeys(
          children: [
            ArcadeButton(
              id: 'agents.tools',
              label: owner ? texts.agentsLimitsChooseTools : texts.agentsLimitsSeeTools,
              size: ButtonSize.sm,
              expanded: _open,
              onPressed: () => setState(() => _open = !_open),
            ),
          ],
        ),
        if (_open)
          for (final group in toolGroups(texts, settings.tools))
            AgentToolGroupBox(
              key: ValueKey(group.id),
              name: group.name,
              heading: !owner,
              children: [
                for (final tool in group.tools)
                  owner
                      ? Align(
                          key: ValueKey(tool.name),
                          alignment: AlignmentDirectional.centerStart,
                          child: ArcadeToggle(
                            id: 'agents.tool.${tool.name}',
                            label: toolLabel(texts, tool.name),
                            value: !off.contains(tool.name),
                            dimmed: !settings.enabled,
                            onChanged: (_) {},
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
    );
  }

  /// "Switched off: Delete a task. Only the owner of the household changes this."
  String _inWords(AppLocalizations texts, AgentSettings settings, Set<String> off) {
    final names = [
      for (final tool in settings.tools)
        if (off.contains(tool.name)) toolLabel(texts, tool.name),
    ];
    final tools = names.isEmpty
        ? texts.agentsLimitsAllAllowed
        : texts.agentsLimitsSomeOff(tools: ref.watch(formatProvider).list(names));
    return '$tools ${texts.agentsLimitsOwnerOnly}';
  }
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
