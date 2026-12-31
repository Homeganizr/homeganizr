import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';

/// The words of a question to the owner about another member.
typedef OwnerQuestion = ({
  String bar,
  String title,
  String text,
  String passwordHint,
  String keepLabel,
  String confirmLabel,
});

/// Asks the owner for their password, and gives it to [send]. [row] is the context of the key in the member's row: the
/// dialog closes by itself when that key goes, because it was done elsewhere.
///
/// [id] names the dialog and its parts for tests. Answers true when it is done.
Future<bool> showOwnerPasswordDialog(
  BuildContext row, {
  required String id,
  required OwnerQuestion words,
  required Future<Outcome<Object?>> Function(String password) send,
}) async {
  final sending = OnceGuard();
  final done = await showArcadeDialog<bool>(
    row,
    canClose: () => !sending.busy,
    builder: (context) => _OwnerPasswordDialog(id: id, words: words, send: send, sending: sending),
  );
  sending.dispose();
  return done ?? false;
}

enum _Field { password }

class _OwnerPasswordDialog extends StatefulWidget {
  const _OwnerPasswordDialog({required this.id, required this.words, required this.send, required this.sending});

  final String id;
  final OwnerQuestion words;
  final Future<Outcome<Object?>> Function(String password) send;
  final OnceGuard sending;

  @override
  State<_OwnerPasswordDialog> createState() => _OwnerPasswordDialogState();
}

class _OwnerPasswordDialogState extends State<_OwnerPasswordDialog> {
  final _password = PasswordController();
  final _problem = FormProblem(_Field.values);

  @override
  void dispose() {
    _password.dispose();
    _problem.dispose();
    super.dispose();
  }

  void _send() => unawaited(
    widget.sending.run(() async {
      readBrowserFields();
      _problem.clear();
      final texts = context.l10n;
      if (passwordAgainProblem(texts, _password.text) case final wrong?) return _problem.show(wrong, _Field.password);
      final outcome = await widget.send(_password.text);
      if (!mounted) return;
      switch (outcome) {
        case Refused(:final words):
          if (passwordRefusal(texts, outcome, failed: texts.membersNoteFailed) case final refused?) {
            _password.clear();
            _problem.show(refused, _Field.password);
          } else {
            _problem.show(words ?? texts.membersNoteFailed);
          }
        case Done():
          Navigator.of(context).pop(true);
        case Dropped():
          Navigator.of(context).pop(false);
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final words = widget.words;
    return ListenableBuilder(
      listenable: Listenable.merge([_problem, widget.sending]),
      builder: (context, _) => ArcadeDialog(
        id: id,
        barLabel: words.bar,
        title: words.title,
        note: NoteRegion(
          id: 'dialog.$id',
          gap: 10,
          child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
        ),
        actions: [
          ArcadeButton(
            id: '$id.keep',
            label: words.keepLabel,
            busy: widget.sending.busy,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          ArcadeButton(
            id: '$id.confirm',
            label: words.confirmLabel,
            variant: ButtonVariant.primary,
            busy: widget.sending.busy,
            onPressed: _send,
          ),
        ],
        children: [
          DialogText(words.text),
          PasswordGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: PasswordAgainField(
              id: '$id.password',
              hint: words.passwordHint,
              controller: _password,
              focusNode: _problem.node(_Field.password),
              error: _problem.at(_Field.password),
              busy: widget.sending.busy,
              onChanged: () => _problem.changed(_Field.password),
              onSubmitted: _send,
            ),
          ),
        ],
      ),
    );
  }
}
