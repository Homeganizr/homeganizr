import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';
import 'members_writes.dart';
import 'parts/keep_focus.dart';
import 'password_again.dart';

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
      final texts = context.l10n;
      _problem.clear();
      final name = trimSpaces(_name.text);
      final email = _email.text.trim();
      final password = _password.text;
      if (name.isEmpty) return _problem.show(texts.membersNoteInvalidName, AddMemberField.name);
      if (email.isEmpty) return _problem.show(texts.membersNoteInvalidEmail, AddMemberField.email);
      if (passwordProblem(texts, password) case final wrong?) return _problem.show(wrong, AddMemberField.password);
      widget.onSend();
      final outcome = await ref.read(membersWritesProvider).invite(name: name, email: email, password: password);
      if (!mounted) return;
      switch (outcome) {
        case Done():
          for (final TextEditingController field in [_name, _email, _password]) {
            field.clear();
          }
          announce(context.l10n.membersInvited(name: name));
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
    // A limit stands at the address too, as in the React app.
    final field = refused.code == 'invalid_name' ? AddMemberField.name : AddMemberField.email;
    _problem.show(inviteRefusal(texts, refused), field, isHere);
  }

  /// Enter in a field. Flutter takes the focus away from the field at that key; a browser does not.
  void _submitFrom(AddMemberField field) {
    _problem.focus(field);
    _submit(field);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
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
              onChanged: (_) => _problem.changed(AddMemberField.name),
              onSubmitted: (_) => _submitFrom(AddMemberField.name),
            ),
            const SizedBox(height: 14),
            ArcadeTextInput(
              id: 'member.email',
              label: texts.membersEmailLabel,
              hint: texts.membersEmailHint,
              controller: _email,
              focusNode: _problem.node(AddMemberField.email),
              error: _problem.at(AddMemberField.email),
              busy: _sending.busy,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.go,
              onChanged: (_) => _problem.changed(AddMemberField.email),
              onSubmitted: (_) => _submitFrom(AddMemberField.email),
            ),
            const SizedBox(height: 10),
            PasswordAgain(
              id: 'member.password',
              controller: _password,
              focusNode: _problem.node(AddMemberField.password),
              error: _problem.at(AddMemberField.password),
              busy: _sending.busy,
              onChanged: () => _problem.changed(AddMemberField.password),
              onSubmitted: () => _submit(AddMemberField.password),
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

/// [text] without the spaces at both ends, as the server drops them. Not `trim`: that also drops tabs and line breaks,
/// which the server must see so that it can refuse them.
String trimSpaces(String text) => text.replaceAll(_spacesAtTheEnds, '');

// The look-behind lets the end start once for each run of spaces, so that a long run is not read again and again.
final _spacesAtTheEnds = RegExp(r'^\p{Zs}+|(?<!\p{Zs})\p{Zs}+$', unicode: true);
