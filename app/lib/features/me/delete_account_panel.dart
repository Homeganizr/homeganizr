import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/form/form_problem.dart';
import '../../core/household/members.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_feature.dart';
import '../../core/server/server_health.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/demo_note.dart';
import '../../shell/list_read.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';
import '../../shell/server_too_old_note.dart';
import '../../shell/shell.dart';
import 'me_writes.dart';

/// "Delete account": the warning, the password and the key. The household's owner reads why not instead: they hand the
/// household over first, and the last member stays.
class DeleteAccountPanel extends ConsumerStatefulWidget {
  const DeleteAccountPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<DeleteAccountPanel> createState() => _DeleteAccountPanelState();
}

class _DeleteAccountPanelState extends ConsumerState<DeleteAccountPanel> {
  final _place = FocusPlace.placeNode('delete account');

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isOwner = ref.watch(meProvider.select((me) => me?.member.owner ?? false));
    return Panel(
      id: 'delete-account',
      number: widget.number,
      title: texts.deleteAccountTitle,
      child: FocusPlace(
        node: _place,
        child: ref.watch(isPublicDemoProvider)
            ? const DemoNote('delete-account')
            : !ref.watch(serverHasProvider(ServerFeature.deleteAccount))
            ? const ServerTooOldNote('delete-account')
            : isOwner
            ? ListRead(
                id: 'delete-account',
                answer: ref.watch(householdMembersProvider),
                loading: texts.deleteAccountLoading,
                failed: texts.deleteAccountLoadFailed,
                retry: texts.sessionRetry,
                onRetry: ref.read(householdMembersProvider.notifier).tryAgain,
                place: _place,
                builder: (context, members) => members.length > 1
                    ? ArcadeText.rich(
                        TextSpan(
                          children: richText(texts.deleteAccountOwner, {
                            'house': (children) => TextLink.span(
                              context,
                              TextSpan(children: children).toPlainText(),
                              id: 'delete-account.house',
                              url: '/house',
                              onPressed: () => context.go('/house'),
                            ),
                          }),
                        ),
                        style: context.type.body,
                      )
                    : ArcadeText(texts.deleteAccountLast, style: context.type.body),
              )
            : _DeleteAccountForm(place: _place),
      ),
    );
  }
}

enum _Field { password }

class _DeleteAccountForm extends ConsumerStatefulWidget {
  const _DeleteAccountForm({required this.place});

  final FocusNode place;

  @override
  ConsumerState<_DeleteAccountForm> createState() => _DeleteAccountFormState();
}

class _DeleteAccountFormState extends ConsumerState<_DeleteAccountForm> {
  final _password = PasswordController();
  final _problem = FormProblem(_Field.values);
  final _deleting = OnceGuard();

  @override
  void dispose() {
    _password.dispose();
    _problem.dispose();
    _deleting.dispose();
    super.dispose();
  }

  void _delete() => unawaited(
    _deleting.run(() async {
      readBrowserFields();
      _problem.clear();
      final texts = context.l10n;
      if (passwordAgainProblem(texts, _password.text) case final wrong?) return _problem.show(wrong, _Field.password);
      final outcome = await ref.read(meWritesProvider).deleteAccount(password: _password.text);
      if (!mounted) return;
      switch (outcome) {
        case Refused(:final words):
          final isHere = keyboardStillIn(widget.place);
          if (passwordRefusal(texts, outcome, failed: texts.deleteAccountFailed) case final refused?) {
            _password.clear();
            _problem.show(refused, _Field.password, isHere);
          } else {
            _problem.show(words ?? texts.deleteAccountFailed, null, isHere);
          }
        // The session is over, and this screen with it.
        case Done() || Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final type = context.type;
    return ListenableBuilder(
      listenable: Listenable.merge([_problem, _deleting]),
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ArcadeText.rich(
            TextSpan(
              children: richText(texts.deleteAccountWarning, {
                'b': (children) => TextSpan(style: type.bodyStrong, children: children),
              }),
            ),
            style: type.body,
          ),
          const SizedBox(height: ArcadeSpace.s4),
          PasswordGroup(
            onDisposeAction: AutofillContextAction.cancel,
            child: PasswordAgainField(
              id: 'delete-account.password',
              hint: texts.deleteAccountPasswordHint,
              controller: _password,
              focusNode: _problem.node(_Field.password),
              error: _problem.at(_Field.password),
              busy: _deleting.busy,
              onChanged: () => _problem.changed(_Field.password),
              onSubmitted: _delete,
            ),
          ),
          NoteRegion(
            id: 'delete-account',
            gap: ArcadeSpace.s3,
            child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
          ),
          const SizedBox(height: ArcadeSpace.s4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
              child: ArcadeButton(
                id: 'delete-account',
                label: texts.deleteAccountKey,
                variant: ButtonVariant.discard,
                busy: _deleting.busy,
                onPressed: _delete,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
