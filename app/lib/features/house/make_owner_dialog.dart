import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart' show ListedMember;
import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';
import 'member_writes.dart';

/// Asks the owner for their password, and makes [member] the owner. [row] is the context of the key in the member's row:
/// the dialog closes by itself when the member goes, or when the household gets another owner elsewhere.
///
/// Answers true when it is done.
Future<bool> showMakeOwner(BuildContext row, ListedMember member) async {
  final sending = OnceGuard();
  final done = await showArcadeDialog<bool>(
    row,
    canClose: () => !sending.busy,
    builder: (context) => _MakeOwnerDialog(member: member, sending: sending),
  );
  sending.dispose();
  return done ?? false;
}

enum _Field { password }

class _MakeOwnerDialog extends ConsumerStatefulWidget {
  const _MakeOwnerDialog({required this.member, required this.sending});

  final ListedMember member;
  final OnceGuard sending;

  @override
  ConsumerState<_MakeOwnerDialog> createState() => _MakeOwnerDialogState();
}

class _MakeOwnerDialogState extends ConsumerState<_MakeOwnerDialog> {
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
      final outcome = await ref.read(memberWritesProvider).makeOwner(widget.member.id, password: _password.text);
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
    final texts = context.l10n;
    final name = widget.member.name;
    return ListenableBuilder(
      listenable: Listenable.merge([_problem, widget.sending]),
      builder: (context, _) => ArcadeDialog(
        id: 'member.make-owner',
        barLabel: texts.membersMakeOwnerBar,
        title: texts.membersMakeOwnerTitle(name: name),
        note: NoteRegion(
          id: 'dialog.member.make-owner',
          gap: 10,
          child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
        ),
        actions: [
          ArcadeButton(
            id: 'member.make-owner.keep',
            label: texts.membersMakeOwnerKeepKey,
            busy: widget.sending.busy,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          ArcadeButton(
            id: 'member.make-owner.confirm',
            label: texts.membersMakeOwnerKey,
            variant: ButtonVariant.primary,
            busy: widget.sending.busy,
            onPressed: _send,
          ),
        ],
        children: [
          DialogText(texts.membersMakeOwnerText(name: name)),
          PasswordGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: PasswordAgainField(
              id: 'member.make-owner.password',
              hint: texts.membersMakeOwnerPasswordHint,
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
