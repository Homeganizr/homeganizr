import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/form/form_problem.dart';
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
import 'email_change_query.dart';
import 'me_writes.dart';
import 'panel_key.dart';

enum _Field { email, password }

/// "Email": the address that the member signs in with, the change that waits for its link, and the form that asks for
/// one. A new request takes the place of the one that waits.
///
/// Nothing here tells whether an address can be used: the member is sent to the mailbox of the new one.
class EmailPanel extends ConsumerStatefulWidget {
  const EmailPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<EmailPanel> createState() => _EmailPanelState();
}

class _EmailPanelState extends ConsumerState<EmailPanel> {
  final _place = FocusPlace.placeNode('email');
  final _email = TextEditingController();
  final _password = PasswordController();
  final _problem = FormProblem(_Field.values);
  final _sending = OnceGuard();
  final _cancelling = OnceGuard();

  /// Why the change that waits was not cancelled.
  String? _notCancelled;

  @override
  void dispose() {
    _place.dispose();
    _email.dispose();
    _password.dispose();
    _problem.dispose();
    _sending.dispose();
    _cancelling.dispose();
    super.dispose();
  }

  void _send() => unawaited(
    _sending.run(() async {
      readBrowserFields();
      _problem.clear();
      if (_notCancelled != null) setState(() => _notCancelled = null);
      final texts = context.l10n;
      final email = _email.text.trim();
      if (email.isEmpty) return _problem.show(texts.screensSetupEmailInvalid, _Field.email);
      if (passwordAgainProblem(texts, _password.text) case final wrong?) return _problem.show(wrong, _Field.password);
      final outcome = await ref.read(meWritesProvider).askForEmail(password: _password.text, email: email);
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          _email.clear();
          _password.clear();
          announce('${plainText(texts.emailWaiting(email: data.email))} ${_waitingNote(texts)}');
        case Refused(:final words):
          final isHere = keyboardStillIn(_place);
          if (passwordRefusal(texts, outcome, failed: texts.emailFailed) case final refused?) {
            _password.clear();
            _problem.show(refused, _Field.password, isHere);
          } else {
            final aboutEmail = const {'invalid_email', 'email_unchanged'}.contains(outcome.code);
            _problem.show(words ?? texts.emailFailed, aboutEmail ? _Field.email : null, isHere);
          }
        case Dropped():
      }
    }),
  );

  void _cancel() => unawaited(
    _cancelling.run(() async {
      setState(() => _notCancelled = null);
      final outcome = await ref.read(meWritesProvider).cancelEmail();
      if (!mounted) return;
      switch (outcome) {
        case Done():
          announce(context.l10n.emailCancelled);
          // Its key is about to go.
          moveKeyboard(_problem.node(_Field.email), scope: _place);
        case Refused(:final words):
          setState(() => _notCancelled = words ?? context.l10n.emailFailed);
        case Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final type = context.type;
    final email = ref.watch(meProvider.select((me) => me?.member.email));
    final isDemo = ref.watch(demoProvider) != null;
    final isPublic = ref.watch(isPublicDemoProvider);
    TextSpan strong(List<InlineSpan> children) => TextSpan(style: type.bodyStrong, children: children);
    final current = ArcadeText.rich(
      TextSpan(children: richText(texts.emailCurrent(email: email ?? ''), {'b': strong})),
      style: type.body,
    );
    if (!ref.watch(serverHasProvider(ServerFeature.changeEmail))) {
      return Panel(
        id: 'email',
        number: widget.number,
        title: texts.emailTitle,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ArcadeSpace.s4,
          children: [current, const ServerTooOldNote('email')],
        ),
      );
    }
    // To watch the change is to ask for it.
    final change = ref.watch(myEmailChangeProvider);
    // The note is about the change that was there.
    ref.listen(myEmailChangeProvider.select((answer) => answer.data?.waiting?.email), (_, _) {
      if (_notCancelled != null) setState(() => _notCancelled = null);
    });
    return Panel(
      id: 'email',
      number: widget.number,
      title: texts.emailTitle,
      child: FocusPlace(
        node: _place,
        child: ListenableBuilder(
          listenable: Listenable.merge([_problem, _sending, _cancelling]),
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              current,
              ListRead(
                id: 'email-change',
                answer: change,
                loading: texts.emailLoading,
                failed: texts.emailLoadFailed,
                retry: texts.sessionRetry,
                onRetry: ref.read(myEmailChangeProvider.notifier).tryAgain,
                place: _place,
                builder: (context, state) => switch (state.waiting) {
                  final change? => _waiting(texts, change, strong),
                  null => const SizedBox.shrink(),
                },
              ),
              const SizedBox(height: ArcadeSpace.s4),
              if (isPublic)
                const DemoNote('email')
              else ...[
                ArcadeTextInput(
                  id: 'email.new',
                  label: texts.emailNewLabel,
                  hint: isDemo ? texts.demoEmailChange : texts.emailNewHint,
                  controller: _email,
                  focusNode: _problem.node(_Field.email),
                  error: _problem.at(_Field.email),
                  busy: _sending.busy,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.go,
                  onChanged: (_) => _problem.changed(_Field.email),
                  onSubmitted: (_) {
                    _problem.focus(_Field.email);
                    _send();
                  },
                ),
                const SizedBox(height: 10),
                PasswordGroup(
                  onDisposeAction: AutofillContextAction.cancel,
                  child: PasswordAgainField(
                    id: 'email.password',
                    hint: texts.emailPasswordHint,
                    controller: _password,
                    focusNode: _problem.node(_Field.password),
                    error: _problem.at(_Field.password),
                    busy: _sending.busy,
                    onChanged: () => _problem.changed(_Field.password),
                    onSubmitted: _send,
                  ),
                ),
                NoteRegion(
                  id: 'email',
                  gap: ArcadeSpace.s3,
                  child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
                ),
                const SizedBox(height: ArcadeSpace.s4),
                PanelKey(id: 'email.send', label: texts.emailSendKey, busy: _sending.busy, onPressed: _send),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// What there is to do. A demo sends no link to open.
  String _waitingNote(AppLocalizations texts) =>
      ref.read(demoProvider) == null ? texts.emailWaitingNote : texts.demoEmailChange;

  Widget _waiting(AppLocalizations texts, EmailChange change, TextSpan Function(List<InlineSpan> children) strong) =>
      Padding(
        padding: const EdgeInsets.only(top: ArcadeSpace.s4),
        child: PageSection(
          id: 'email-waiting',
          label: plainText(texts.emailWaiting(email: change.email)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArcadeText.rich(
                TextSpan(children: richText(texts.emailWaiting(email: change.email), {'b': strong})),
                style: context.type.body,
              ),
              const SizedBox(height: ArcadeSpace.s2),
              ArcadeText(_waitingNote(texts), style: context.type.bodyDim),
              const SizedBox(height: ArcadeSpace.s3),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                  child: ArcadeButton(
                    id: 'email.cancel',
                    label: texts.emailCancelKey,
                    size: ButtonSize.sm,
                    busy: _cancelling.busy,
                    onPressed: _cancel,
                  ),
                ),
              ),
              NoteRegion(
                id: 'email-waiting',
                gap: ArcadeSpace.s2,
                child: _notCancelled == null ? null : Note(_notCancelled!, look: NoteLook.field),
              ),
            ],
          ),
        ),
      );
}
