import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/form/form_problem.dart';
import '../../core/form/trim_spaces.dart';
import '../../core/household/member_color.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_feature.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/server_too_old_note.dart';
import '../../shell/shell.dart';
import 'me_writes.dart';
import 'panel_key.dart';

enum _Field { name }

/// "Profile": the member's own name and colour, as everyone in the household sees them. Nobody changes another member's.
class ProfilePanel extends ConsumerStatefulWidget {
  const ProfilePanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<ProfilePanel> createState() => _ProfilePanelState();
}

class _ProfilePanelState extends ConsumerState<ProfilePanel> {
  final _place = FocusPlace.placeNode('profile');
  late final TextEditingController _name;
  final _problem = FormProblem(_Field.values);
  final _saving = OnceGuard();

  /// The colour that was pressed and is not saved yet.
  MemberColor? _colour;

  /// Not at the first use: with an older server there is none before [dispose], which may not read a provider.
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: ref.read(meProvider)?.member.name);
  }

  @override
  void dispose() {
    _place.dispose();
    _name.dispose();
    _problem.dispose();
    _saving.dispose();
    super.dispose();
  }

  /// A name changed in another window takes the place of the old one, but not of what is being typed.
  void _onMe(Me? before, Me? after) {
    if (before == null || after == null) return;
    if (_name.text == before.member.name) _name.text = after.member.name;
  }

  void _save() => unawaited(
    _saving.run(() async {
      _problem.clear();
      final texts = context.l10n;
      final member = ref.read(meProvider)?.member;
      if (member == null) return;
      final name = trimSpaces(_name.text);
      if (name.isEmpty) return _problem.show(texts.membersNoteInvalidName, _Field.name);
      final colour = _colour == member.colour.mark ? null : _colour;
      final outcome = await ref
          .read(meWritesProvider)
          .profile(name: name, colour: colour == null ? null : MemberColour.fromJson(colour.name));
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          // As the server cleaned it.
          _name.text = data.member.name;
          setState(() => _colour = null);
          announce(context.l10n.profileSaved);
        case Refused(:final words, :final code):
          if (code == 'colour_taken') setState(() => _colour = null);
          _problem.show(
            words ?? texts.profileFailed,
            code == 'invalid_name' ? _Field.name : null,
            keyboardStillIn(_place),
          );
        case Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    ref.listen<Me?>(meProvider, _onMe);
    final member = ref.watch(meProvider)?.member;
    if (member == null) return const SizedBox.shrink();
    if (!ref.watch(serverHasProvider(ServerFeature.changeProfile))) {
      return Panel(
        id: 'profile',
        number: widget.number,
        title: texts.profileTitle,
        child: const ServerTooOldNote('profile'),
      );
    }
    final taken = {
      for (final other in ref.watch(householdMembersProvider).data ?? const <ListedMember>[])
        if (other.id != member.id) other.colour.mark,
    };
    return Panel(
      id: 'profile',
      number: widget.number,
      title: texts.profileTitle,
      child: FocusPlace(
        node: _place,
        child: ListenableBuilder(
          listenable: Listenable.merge([_problem, _saving]),
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArcadeText(texts.profileNote, style: context.type.bodyDim),
              const SizedBox(height: ArcadeSpace.s4),
              ArcadeTextInput(
                id: 'profile.name',
                label: texts.membersNameLabel,
                controller: _name,
                focusNode: _problem.node(_Field.name),
                error: _problem.at(_Field.name),
                busy: _saving.busy,
                textInputAction: TextInputAction.go,
                onChanged: (_) => _problem.changed(_Field.name),
                onSubmitted: (_) {
                  _problem.focus(_Field.name);
                  _save();
                },
              ),
              const SizedBox(height: 14),
              SegmentedControl(
                id: 'profile.colour',
                legend: texts.profileColourLegend,
                value: (_colour ?? member.colour.mark).name,
                busy: _saving.busy,
                options: [
                  for (final color in MemberColor.values)
                    SegmentedOption(
                      color.name,
                      _colourName(texts, color),
                      mark: color,
                      disabled: taken.contains(color),
                    ),
                ],
                onChanged: (value) => setState(() => _colour = MemberColor.values.byName(value)),
              ),
              if (taken.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: ArcadeSpace.s2),
                  child: ArcadeText(texts.profileColourNote, style: context.type.small),
                ),
              NoteRegion(
                id: 'profile',
                gap: ArcadeSpace.s3,
                child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
              ),
              const SizedBox(height: ArcadeSpace.s4),
              PanelKey(id: 'profile.save', label: texts.profileSaveKey, busy: _saving.busy, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}

String _colourName(AppLocalizations texts, MemberColor color) => switch (color) {
  MemberColor.magenta => texts.profileColoursMagenta,
  MemberColor.yellow => texts.profileColoursYellow,
  MemberColor.lime => texts.profileColoursLime,
  MemberColor.violet => texts.profileColoursViolet,
  MemberColor.sky => texts.profileColoursSky,
};
