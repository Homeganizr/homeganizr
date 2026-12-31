import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/form/form_problem.dart';
import '../../core/form/trim_spaces.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_health.dart';
import '../../design/design.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';
import '../../shell/shell.dart';
import 'member_writes.dart';

enum AddMemberField { name, email, password }

/// "Add a member": a name, an email and the owner's own password, asked again. Only the owner sees it.
///
/// What is typed belongs to this form, so a list that changes above it loses nothing. The password lives in its field
/// until the request goes, and is emptied after a success and after a refused password.
class AddMemberForm extends ConsumerStatefulWidget {
  const AddMemberForm({super.key, required this.problem, required this.onSend});

  /// The panel keeps it, because it moves the focus to the name when a row goes and no other is left.
  final FormProblem<AddMemberField> problem;

  /// An invite goes out: a note about an earlier request does not stay beside it.
  final VoidCallback onSend;

  @override
  ConsumerState<AddMemberForm> createState() => _AddMemberFormState();
}

class _AddMemberFormState extends ConsumerState<AddMemberForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = PasswordController();
  final _form = FocusNode(debugLabel: 'add a member', canRequestFocus: false, skipTraversal: true);
  final _sending = OnceGuard();

  /// The note at a field is the server's refusal of the invite: a change of any field takes it away.
  bool _refusedInvite = false;

  FormProblem<AddMemberField> get _problem => widget.problem;

  @override
  void dispose() {
    for (final field in [_name, _email, _password]) {
      field.dispose();
    }
    _form.dispose();
    _sending.dispose();
    super.dispose();
  }

  /// Whether an answer may move the focus: the keyboard is still where the invite was sent from, a field or the key, or
  /// nowhere. From another field, what is typed there would go on in the wrong one.
  bool _mayMoveFocus(AddMemberField? from) =>
      keyboardStillIn(_form) && !AddMemberField.values.any((field) => field != from && _problem.node(field).hasFocus);

  /// [from] is the field where Enter was pressed, or null for the key.
  void _submit([AddMemberField? from]) => unawaited(
    _sending.run(() async {
      readBrowserFields();
      final texts = context.l10n;
      _problem.clear();
      _refusedInvite = false;
      final name = trimSpaces(_name.text);
      final email = _email.text.trim();
      final password = _password.text;
      if (name.isEmpty) return _problem.show(texts.membersNoteInvalidName, AddMemberField.name);
      if (email.isEmpty) return _problem.show(texts.membersNoteInvalidEmail, AddMemberField.email);
      if (passwordAgainProblem(texts, password) case final wrong?) return _problem.show(wrong, AddMemberField.password);
      widget.onSend();
      final outcome = await ref.read(memberWritesProvider).invite(name: name, email: email, password: password);
      if (!mounted) return;
      switch (outcome) {
        case Done():
          for (final TextEditingController field in [_name, _email, _password]) {
            field.clear();
          }
          final texts = context.l10n;
          announce(ref.read(demoProvider) == null ? texts.membersInvited(name: name) : texts.demoInvited(name: name));
          // Ready for the next one.
          if (_mayMoveFocus(from)) _problem.focusAfterAnswer(AddMemberField.name);
        case Refused():
          _refused(outcome, from);
        case Dropped():
      }
    }),
  );

  void _refused(Refused<Object?> refused, AddMemberField? from) {
    final texts = context.l10n;
    final isHere = _mayMoveFocus(from);
    if (passwordRefusal(texts, refused, failed: texts.membersNoteFailed) case final words?) {
      _password.clear();
      return _problem.show(words, AddMemberField.password, isHere);
    }
    // A limit stands at the address too.
    final field = refused.code == 'invalid_name' ? AddMemberField.name : AddMemberField.email;
    _refusedInvite = true;
    _problem.show(inviteRefusal(texts, refused), field, isHere);
  }

  void _changed(AddMemberField field) => _refusedInvite ? _problem.clear() : _problem.changed(field);

  /// Enter in a field.
  void _submitFrom(AddMemberField field) {
    _problem.focus(field);
    _submit(field);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isDemo = ref.watch(demoProvider) != null;
    return Focus(
      focusNode: _form,
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([_problem, _sending]),
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DashedRule(),
            const SizedBox(height: 18),
            SmallLabel(texts.membersAddTitle, tint: Tint.yellow),
            const SizedBox(height: 10),
            ArcadeTextInput(
              id: 'member.name',
              label: texts.membersNameLabel,
              controller: _name,
              focusNode: _problem.node(AddMemberField.name),
              error: _problem.at(AddMemberField.name),
              busy: _sending.busy,
              textInputAction: TextInputAction.go,
              onChanged: (_) => _changed(AddMemberField.name),
              onSubmitted: (_) => _submitFrom(AddMemberField.name),
            ),
            const SizedBox(height: 14),
            ArcadeTextInput(
              id: 'member.email',
              label: texts.membersEmailLabel,
              hint: isDemo ? texts.demoNoEmail : texts.membersEmailHint,
              controller: _email,
              focusNode: _problem.node(AddMemberField.email),
              error: _problem.at(AddMemberField.email),
              busy: _sending.busy,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.go,
              onChanged: (_) => _changed(AddMemberField.email),
              onSubmitted: (_) => _submitFrom(AddMemberField.email),
            ),
            const SizedBox(height: 10),
            PasswordGroup(
              onDisposeAction: AutofillContextAction.cancel,
              child: PasswordAgainField(
                id: 'member.password',
                controller: _password,
                focusNode: _problem.node(AddMemberField.password),
                error: _problem.at(AddMemberField.password),
                busy: _sending.busy,
                onChanged: () => _changed(AddMemberField.password),
                onSubmitted: () => _submit(AddMemberField.password),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'member.add',
                  label: texts.membersAddKey,
                  variant: ButtonVariant.primary,
                  busy: _sending.busy,
                  onPressed: _submit,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
