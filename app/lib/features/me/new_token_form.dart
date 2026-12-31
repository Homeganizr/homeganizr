import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/form/form_problem.dart';
import '../../core/form/trim_spaces.dart';
import '../../core/household/agent_limits.dart';
import '../../core/household/day_label.dart';
import '../../core/household/tool_labels.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_health.dart';
import '../../design/design.dart';
import '../../shell/agent_section.dart';
import '../../shell/demo_note.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';
import '../../shell/shell.dart';
import 'new_token_once.dart';
import 'token_writes.dart';

enum _Field { name, password }

/// "New token" and, once it is made, the token itself, shown once in place of the form.
///
/// What is typed belongs to this form, so a list that changes under it loses nothing. The password lives in its field,
/// in this state, and is emptied as soon as a token is made. The secret lives in [_NewTokenFormState._secret] only:
/// "Done", leaving the screen and another session empty it.
class NewTokenForm extends ConsumerStatefulWidget {
  const NewTokenForm({super.key});

  @override
  ConsumerState<NewTokenForm> createState() => _NewTokenFormState();
}

class _NewTokenFormState extends ConsumerState<NewTokenForm> {
  final _place = FocusPlace.placeNode('new token');
  final _name = TextEditingController();
  final _password = PasswordController();
  final _problem = FormProblem(_Field.values);
  final _creating = OnceGuard();
  AgentAccess _access = AgentAccess.read;
  _Lifetime _lifetime = _Lifetime.days90;

  /// The tools that the member turned off, by name: a tool that arrives later is chosen, as the others were.
  final _left = <String>{};
  bool _open = false;

  /// The new token, while it is shown. The one place in the app that holds it.
  final _secret = TextEditingController();
  final _onceHeading = FocusNode(debugLabel: 'your new token', skipTraversal: true);

  /// The last moment of the token that is shown. Null while the form is shown.
  DateTime? _goodUntil;

  @override
  void dispose() {
    _secret
      ..clear()
      ..dispose();
    _password
      ..clear()
      ..dispose();
    _name.dispose();
    _place.dispose();
    _problem.dispose();
    _creating.dispose();
    _onceHeading.dispose();
    super.dispose();
  }

  /// Why [tool] cannot be chosen, or null.
  String? _lockedBy(AppLocalizations texts, AgentSettings limits, AgentTool tool) {
    if (limits.disabledTools.any((off) => off.value == tool.name)) return texts.agentsFormSwitchedOff;
    return _access == AgentAccess.read && tool.changes ? texts.agentsFormNeedsWrite : null;
  }

  List<AgentToolName> _chosen(AppLocalizations texts, AgentSettings limits) => [
    for (final tool in limits.tools)
      if (_lockedBy(texts, limits, tool) == null && !_left.contains(tool.name)) AgentToolName(tool.name),
  ];

  void _create() => unawaited(
    _creating.run(() async {
      readBrowserFields();
      _problem.clear();
      final texts = context.l10n;
      final name = trimSpaces(_name.text);
      if (name.isEmpty) return _problem.show(texts.agentsFormNoteNeedsName, _Field.name);
      final limits = ref.read(agentLimitsStateProvider).data;
      // While the limits are not known there is nothing to choose from, and the server chooses.
      final tools = limits == null ? null : _chosen(texts, limits);
      if (tools != null && tools.isEmpty) {
        setState(() => _open = true);
        return _problem.show(texts.agentsFormNoTools);
      }
      if (passwordAgainProblem(texts, _password.text) case final wrong?) return _problem.show(wrong, _Field.password);
      final outcome = await ref
          .read(tokenWritesProvider)
          .create(
            CreateAgentTokenRequest(
              password: PasswordAgain(_password.text),
              name: AgentTokenName(name),
              access: _access,
              lifetimeDays: _lifetime.days,
              tools: tools,
            ),
          );
      // The form has gone: the token is shown to nobody.
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          _show(data);
        case Refused():
          // Not from a field that the person has gone on to use.
          final isHere = keyboardStillIn(_place);
          final failed = texts.agentsFormNoteFailed;
          if (passwordRefusal(texts, outcome, failed: failed) case final words?) {
            _password.clear();
            _problem.show(words, _Field.password, isHere);
          } else {
            _problem.show(outcome.words ?? failed, outcome.code == 'invalid_name' ? _Field.name : null, isHere);
          }
        case Dropped():
      }
    }),
  );

  void _show(CreatedAgentToken created) {
    _password.clear();
    _name.clear();
    _secret.text = created.secret;
    setState(() {
      _goodUntil = created.token.expiresAt;
      _access = AgentAccess.read;
      _lifetime = _Lifetime.days90;
      _left.clear();
      _open = false;
    });
    moveKeyboard(_onceHeading, scope: _place);
    announce(context.l10n.agentsFormCreated(name: created.token.name));
  }

  void _done() {
    _secret.clear();
    setState(() => _goodUntil = null);
    moveKeyboard(_problem.node(_Field.name), scope: _place);
    announce(context.l10n.agentsOnceDoneSaid);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final limits = ref.watch(agentLimitsStateProvider.select((answer) => answer.data));
    final goodUntil = _goodUntil;
    final isPublic = ref.watch(isPublicDemoProvider);
    return AgentSection(
      id: 'token-new',
      title: texts.agentsFormTitle,
      place: _place,
      children: [
        // The group of the password stays when the token takes the place of the form: see [PasswordAgainField].
        PasswordGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: goodUntil != null
              ? NewTokenOnce(
                  secret: _secret,
                  goodUntil: ref.watch(dayLabelProvider).short(goodUntil),
                  heading: _onceHeading,
                  onDone: _done,
                )
              : isPublic
              ? const DemoNote('token')
              : ListenableBuilder(
                  listenable: Listenable.merge([_problem, _creating]),
                  builder: (context, _) => _form(texts, limits),
                ),
        ),
      ],
    );
  }

  Widget _form(AppLocalizations texts, AgentSettings? limits) {
    final busy = _creating.busy;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArcadeText(texts.agentsFormForToken, style: context.type.bodyDim),
        const SizedBox(height: ArcadeSpace.s3),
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
              focusNode: _problem.node(_Field.name),
              error: _problem.at(_Field.name),
              busy: busy,
              onChanged: (_) => _problem.changed(_Field.name),
              onSubmitted: (_) {
                _problem.focus(_Field.name);
                _create();
              },
            ),
            SegmentedControl(
              id: 'token.access',
              legend: texts.agentsFormAccessLegend,
              value: _access.toJson(),
              busy: busy,
              onChanged: (value) => setState(() => _access = AgentAccess.fromJson(value)),
              options: [
                SegmentedOption(AgentAccess.read.toJson(), texts.agentsTokensRead),
                SegmentedOption(AgentAccess.readWrite.toJson(), texts.agentsTokensReadWrite),
              ],
            ),
            SegmentedControl(
              id: 'token.days',
              legend: texts.agentsFormGoodForLegend,
              value: _lifetime.name,
              busy: busy,
              onChanged: (value) => setState(() => _lifetime = _Lifetime.values.byName(value)),
              options: [
                SegmentedOption(_Lifetime.days30.name, texts.agentsFormDays30),
                SegmentedOption(_Lifetime.days90.name, texts.agentsFormDays90),
                SegmentedOption(_Lifetime.days365.name, texts.agentsFormYear1),
              ],
            ),
          ],
        ),
        const SizedBox(height: ArcadeSpace.s3),
        if (limits != null)
          for (final part in _tools(texts, limits)) ...[part, const SizedBox(height: ArcadeSpace.s3)],
        PasswordAgainField(
          id: 'token.password',
          controller: _password,
          focusNode: _problem.node(_Field.password),
          error: _problem.at(_Field.password),
          busy: busy,
          onChanged: () => _problem.changed(_Field.password),
          onSubmitted: _create,
        ),
        const SizedBox(height: ArcadeSpace.s3),
        NoteRegion(
          id: 'token.create',
          child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
        ),
        const SizedBox(height: ArcadeSpace.s3),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
            child: ArcadeButton(
              id: 'token.create',
              label: texts.agentsFormCreateKey,
              variant: ButtonVariant.primary,
              busy: busy,
              onPressed: _create,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _tools(AppLocalizations texts, AgentSettings limits) {
    final chosen = _chosen(texts, limits);
    // What was sent is what the token gets: nothing changes while the request is on its way.
    final busy = _creating.busy;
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
        AgentToolGroups(
          children: [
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
                      busy: busy,
                      onChanged: (on) => setState(() => on ? _left.remove(tool.name) : _left.add(tool.name)),
                    ),
                ],
              ),
          ],
        ),
    ];
  }
}

/// How long a token works.
enum _Lifetime {
  days30(CreateAgentTokenRequestLifetimeDays.field30),
  days90(CreateAgentTokenRequestLifetimeDays.field90),
  days365(CreateAgentTokenRequestLifetimeDays.field365);

  const _Lifetime(this.days);
  final CreateAgentTokenRequestLifetimeDays days;
}

/// A tool that the token can have. One that it cannot have is locked, with the reason under it.
class _ToolChoice extends StatelessWidget {
  const _ToolChoice({
    super.key,
    required this.id,
    required this.name,
    required this.chosen,
    required this.lockedBy,
    required this.busy,
    required this.onChanged,
  });

  final String id;
  final String name;
  final bool chosen;
  final String? lockedBy;
  final bool busy;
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
        busy: busy,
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
