import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../../../shell/password.dart';
import '../../../shell/password_controller.dart';
import '../auth_layout.dart';
import '../form_note.dart';
import 'email_links.dart';
import 'link_page.dart';

enum _Field { password }

/// Opens Now in the place of the page of a link: "Back" does not return to a link that was used.
void openNow(GoRouter router) {
  final context = router.routerDelegate.navigatorKey.currentContext;
  if (context != null) Router.neglect(context, () => router.go('/now'));
}

/// The one field of the page of a link. The password lives in the field until the request goes, and the token in
/// [EmailLinks].
class LinkForm extends ConsumerStatefulWidget {
  const LinkForm(this.page, {super.key, required this.entry, required this.onWorking, required this.onSecondStep});

  final LinkPage page;

  /// See [EmailLinks.entryAt].
  final String entry;

  /// Told when a request starts and when it has ended.
  final ValueChanged<bool> onWorking;

  /// The new password is saved, and the member has two-step sign-in on. Told with the proof for the second step.
  final ValueChanged<String> onSecondStep;

  @override
  ConsumerState<LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends ConsumerState<LinkForm> {
  final _password = PasswordController();
  final _node = FocusNode();
  final _sending = OnceGuard();
  final _opening = OnceGuard();
  FormNote<_Field>? _note;

  /// The server found a session, which this page did not know of.
  bool _conflict = false;

  LinkPage get _page => widget.page;

  @override
  void dispose() {
    _password.dispose();
    _node.dispose();
    _sending.dispose();
    _opening.dispose();
    super.dispose();
  }

  void _show(FormNote<_Field>? note, {bool conflict = false}) {
    if (!mounted) return;
    setState(() {
      _note = note;
      _conflict = conflict;
    });
    if (note?.field != null) focusWhenAnswered(_node);
  }

  void _submit() {
    if (_sending.busy || _opening.busy) return;
    readBrowserFields();
    final password = _password.text;
    if (password.isEmpty) return _show(FormNote((texts) => texts.screensSetupPasswordHint, field: _Field.password));
    if (newPasswordProblem(password) case final problem?) {
      return _show(FormNote((texts) => texts.passwordProblem(problem), field: _Field.password));
    }
    final token = ref.read(emailLinksProvider).tokenOf(widget.entry);
    if (token == null) return;
    _show(null);
    unawaited(_sending.run(() => _send(token, password)));
  }

  Future<void> _send(String token, String password) async {
    final page = _page;
    final entry = widget.entry;
    final onWorking = widget.onWorking;
    final onSecondStep = widget.onSecondStep;
    final texts = context.l10n;
    // The form can be gone when the answer comes: everything is read now.
    final container = ProviderScope.containerOf(context, listen: false);
    final links = container.read(emailLinksProvider);
    final router = GoRouter.of(context);
    var unusable = false;
    var entered = false;
    onWorking(true);
    try {
      await container.read(sessionProvider.notifier).enter(() async {
        // Another tab signed in while this waited. The screen says so, and the link stays usable.
        if (container.read(sessionProvider) is SignedIn) return null;
        try {
          final me = await page.send(container.read(apiProvider).session, token: token, password: password);
          entered = true;
          return me;
        } on ServerMessage catch (failure) {
          if (failure.status != 410) rethrow;
          unusable = true;
          return null;
        }
      });
      if (entered) {
        TextInput.finishAutofillContext();
        if (router.state.uri.path == page.path) openNow(router);
        links.forget(entry);
      } else if (unusable) {
        links.forget(entry);
      }
    } on SecondStepNeeded catch (step) {
      if (mounted) TextInput.finishAutofillContext();
      // First: without the link and without a step, the page would say that the link cannot be used.
      onSecondStep(step.proof);
      links.forget(entry);
    } on RequestFailure catch (failure) {
      if (!mounted) return;
      _password.clear();
      switch (failure) {
        case ServerMessage(status: 409):
          _show(FormNote(page.alreadySignedIn), conflict: true);
        case ServerMessage(isExpectedRefusal: true, :final text, :final code):
          _show(FormNote.server(text, texts, field: code == 'password_too_short' ? _Field.password : null));
        default:
          _show(FormNote(page.unavailable));
      }
    } finally {
      onWorking(false);
    }
  }

  /// "Open signed-in account": the server says who that is.
  void _openAccount() {
    if (_sending.busy) return;
    unawaited(_opening.run(_open));
  }

  Future<void> _open() async {
    final page = _page;
    final onWorking = widget.onWorking;
    final router = GoRouter.of(context);
    final session = ref.read(sessionProvider.notifier);
    final server = ref.read(apiProvider).session;
    var entered = false;
    onWorking(true);
    try {
      await session.enter(() async {
        final me = await server.getMe();
        entered = true;
        return me;
      });
      if (entered && router.state.uri.path == page.path) openNow(router);
    } on ServerMessage catch (failure) {
      // Nobody is signed in any more: the form can be sent again.
      failure.status == 401 ? _show(null) : _showUnreachable();
    } on RequestFailure {
      _showUnreachable();
    } finally {
      onWorking(false);
    }
  }

  void _showUnreachable() =>
      _show(FormNote((texts) => '${_page.alreadySignedIn(texts)} ${texts.sessionUnavailable}'), conflict: true);

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final gaps = AuthGaps.compact(context);
    return AuthLayout(
      id: 'form',
      title: _page.title(texts),
      children: [
        FormNoteRegion(id: 'link', note: _note, above: gaps.form, below: gaps.field),
        ListenableBuilder(
          listenable: Listenable.merge([_sending, _opening]),
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PasswordGroup(
                // Only a password that was accepted is worth keeping: see _send.
                onDisposeAction: AutofillContextAction.cancel,
                child: FreshPasswordField(
                  controller: _password,
                  focusNode: _node,
                  builder: (node) => PasswordField(
                    label: _page.passwordLabel(texts),
                    words: texts.showHidePassword,
                    controller: _password,
                    focusNode: node,
                    hint: texts.screensSetupPasswordHint,
                    hintBefore: true,
                    invalidBecause: _note.about(_Field.password, texts),
                    busy: _sending.busy,
                    isNew: true,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) {
                      focusAtEnter(_node);
                      _submit();
                    },
                  ),
                ),
              ),
              SizedBox(height: gaps.start),
              Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'submit',
                  label: _page.submit(texts),
                  variant: ButtonVariant.primary,
                  size: ButtonSize.lg,
                  block: true,
                  busy: _sending.busy,
                  onPressed: _submit,
                ),
              ),
              if (_conflict) ...[
                SizedBox(height: gaps.field),
                ArcadeButton(
                  id: 'open-account',
                  label: _page.openAccount(texts),
                  block: true,
                  busy: _opening.busy,
                  onPressed: _openAccount,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
