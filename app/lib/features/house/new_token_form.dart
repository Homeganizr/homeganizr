import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart' hide PasswordAgain;
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'agent_queries.dart';
import 'agent_section.dart';
import 'parts/keep_focus.dart';
import 'password_again.dart';
import 'tool_labels.dart';

/// "New token". What is typed belongs to this form, so a list that changes under it loses nothing. The password lives in
/// its field, in this state, and nowhere else.
class NewTokenForm extends ConsumerStatefulWidget {
  const NewTokenForm({super.key});

  @override
  ConsumerState<NewTokenForm> createState() => _NewTokenFormState();
}

class _NewTokenFormState extends ConsumerState<NewTokenForm> {
  final _place = FocusPlace.placeNode('new token');
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _nameNode = FocusNode(debugLabel: 'name of the token');
  final _passwordNode = FocusNode(debugLabel: 'password for the token');
  AgentAccess _access = AgentAccess.read;
  String _days = '90';

  /// The tools that the member turned off, by name: a tool that arrives later is chosen, as the others were.
  final _left = <String>{};
  bool _open = false;

  @override
  void dispose() {
    _place.dispose();
    _name.dispose();
    _password.dispose();
    _nameNode.dispose();
    _passwordNode.dispose();
    super.dispose();
  }

  /// Why [tool] cannot be chosen, or null.
  String? _lockedBy(AppLocalizations texts, AgentSettings limits, AgentTool tool) {
    if (limits.disabledTools.any((off) => off.value == tool.name)) return texts.agentsFormSwitchedOff;
    return _access == AgentAccess.read && tool.changes ? texts.agentsFormNeedsWrite : null;
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final limits = ref.watch(agentLimitsStateProvider.select((answer) => answer.data));
    return AgentSection(
      id: 'token-new',
      title: texts.agentsFormTitle,
      place: _place,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            ArcadeTextInput(
              id: 'token.name',
              label: texts.agentsFormNameLabel,
              hint: texts.agentsFormNameHint,
              controller: _name,
              focusNode: _nameNode,
            ),
            SegmentedControl(
              id: 'token.access',
              legend: texts.agentsFormAccessLegend,
              value: _access.toJson(),
              onChanged: (value) => setState(() => _access = AgentAccess.fromJson(value)),
              options: [
                SegmentedOption(AgentAccess.read.toJson(), texts.agentsTokensRead),
                SegmentedOption(AgentAccess.readWrite.toJson(), texts.agentsTokensReadWrite),
              ],
            ),
            SegmentedControl(
              id: 'token.days',
              legend: texts.agentsFormGoodForLegend,
              value: _days,
              onChanged: (value) => setState(() => _days = value),
              options: [
                SegmentedOption('30', texts.agentsFormDays30),
                SegmentedOption('90', texts.agentsFormDays90),
                SegmentedOption('365', texts.agentsFormYear1),
              ],
            ),
          ],
        ),
        if (limits != null) ..._tools(texts, limits),
        // Only a password that was right is worth keeping, and this one the browser already has.
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: PasswordAgain(
            id: 'token.password',
            controller: _password,
            focusNode: _passwordNode,
            problem: null,
            busy: false,
            onChanged: () {},
            onSubmitted: () {},
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
            child: ArcadeButton(
              id: 'token.create',
              label: texts.agentsFormCreateKey,
              variant: ButtonVariant.primary,
              onPressed: () {},
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _tools(AppLocalizations texts, AgentSettings limits) {
    final chosen = limits.tools.where((tool) => _lockedBy(texts, limits, tool) == null && !_left.contains(tool.name));
    return [
      AgentKeys(
        children: [
          ArcadeButton(
            id: 'token.tools',
            label: texts.agentsFormChooseTools,
            size: ButtonSize.sm,
            expanded: _open,
            onPressed: () => setState(() => _open = !_open),
          ),
          ArcadeText(texts.agentsFormToolsChosen(count: chosen.length), style: context.type.small),
        ],
      ),
      if (_open)
        for (final group in toolGroups(texts, limits.tools))
          AgentToolGroupBox(
            key: ValueKey(group.id),
            name: group.name,
            heading: false,
            children: [
              for (final tool in group.tools)
                _ToolChoice(
                  key: ValueKey(tool.name),
                  id: 'token.tool.${tool.name}',
                  name: toolLabel(texts, tool.name),
                  chosen: !_left.contains(tool.name),
                  lockedBy: _lockedBy(texts, limits, tool),
                  onChanged: (on) => setState(() => on ? _left.remove(tool.name) : _left.add(tool.name)),
                ),
            ],
          ),
    ];
  }
}

/// A tool that the token can have. One that it cannot have is locked, with the reason under it.
class _ToolChoice extends StatelessWidget {
  const _ToolChoice({
    super.key,
    required this.id,
    required this.name,
    required this.chosen,
    required this.lockedBy,
    required this.onChanged,
  });

  final String id;
  final String name;
  final bool chosen;
  final String? lockedBy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ArcadeToggle(
        id: id,
        label: name,
        value: lockedBy == null && chosen,
        hint: lockedBy,
        onChanged: lockedBy == null ? onChanged : null,
      ),
      if (lockedBy case final reason?)
        Padding(
          padding: const EdgeInsets.only(bottom: ArcadeSpace.s2),
          // The switch says it to a screen reader.
          child: ExcludeSemantics(child: ArcadeText(reason, style: context.type.small)),
        ),
    ],
  );
}
