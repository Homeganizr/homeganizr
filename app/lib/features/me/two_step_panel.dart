import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart' show TwoStep, TwoStepSetup;
import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_feature.dart';
import '../../core/server/server_health.dart';
import '../../design/design.dart';
import '../../shell/code_field.dart';
import '../../shell/demo_note.dart';
import '../../shell/list_read.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';
import '../../shell/server_too_old_note.dart';
import '../../shell/shell.dart';
import 'two_step_query.dart';
import 'two_step_secrets.dart';
import 'two_step_writes.dart';

enum _Field { password, code }

/// The form that is open while two-step sign-in is on.
enum _Form { newCodes, turnOff }

/// "Two-step sign-in": off, the form that turns it on; then the key for the authenticator app, until a code confirms it;
/// then the recovery codes, once; and on, how many of those are left and the two forms that change it.
///
/// The key and the recovery codes live in this state only. Leaving the screen, another session, "Cancel" and "Done" end
/// them. They stay while the answer to [myTwoStepProvider] changes behind them.
class TwoStepPanel extends ConsumerStatefulWidget {
  const TwoStepPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<TwoStepPanel> createState() => _TwoStepPanelState();
}

class _TwoStepPanelState extends ConsumerState<TwoStepPanel> {
  final _place = FocusPlace.placeNode('two-step');
  final _heading = FocusNode(debugLabel: 'the key or the recovery codes', skipTraversal: true);
  final _password = PasswordController();
  final _code = PasswordController();
  final _problem = FormProblem(_Field.values);
  final _sending = OnceGuard();
  CodeKind _kind = CodeKind.app;
  TwoStepSetup? _setup;
  List<String>? _codes;
  _Form? _form;

  @override
  void dispose() {
    _setup = null;
    _codes = null;
    for (final secret in [_password, _code]) {
      secret
        ..clear()
        ..dispose();
    }
    _place.dispose();
    _heading.dispose();
    _problem.dispose();
    _sending.dispose();
    super.dispose();
  }

  /// Takes the step before off the screen, with what was typed in it, and shows the next one.
  void _goTo({TwoStepSetup? setup, List<String>? codes, _Form? form}) {
    _password.clear();
    _code.clear();
    _problem.clear();
    setState(() {
      _setup = setup;
      _codes = codes;
      _form = form;
      _kind = CodeKind.app;
    });
  }

  /// What was typed, or null when it cannot go: the field then says so.
  ({String password, String code})? _typed({required bool password, required bool code}) {
    readBrowserFields();
    _problem.clear();
    final texts = context.l10n;
    final typed = (password: _password.text, code: _code.text.trim());
    if (password) {
      if (passwordAgainProblem(texts, typed.password) case final wrong?) {
        _problem.show(wrong, _Field.password);
        return null;
      }
    }
    if (code) {
      if (codeProblem(texts, typed.code, _kind) case final wrong?) {
        _problem.show(wrong, _Field.code);
        return null;
      }
    }
    return typed;
  }

  void _refused(Refused<Object?> refused) {
    final texts = context.l10n;
    final isHere = keyboardStillIn(_place);
    final failed = texts.passwordFailed;
    final words = refused.words ?? failed;
    switch (refused.code) {
      case 'wrong_code' || 'too_many_codes':
        _code.clear();
        _problem.show(words, _Field.code, isHere);
      // It changed elsewhere, or the key is too old: the state, which is read again, says how it is now.
      case 'two_step_on' || 'two_step_off' || 'two_step_setup_over':
        _goTo();
        _problem.show(words);
        if (isHere) moveKeyboard(_place, scope: _place);
      // Only the key itself is confirmed without the password.
      case 'too_many_attempts' when _setup != null:
        _code.clear();
        _problem.show(words, _Field.code, isHere);
      default:
        if (passwordRefusal(texts, refused, failed: failed) case final aboutPassword?) {
          _password.clear();
          _problem.show(aboutPassword, _Field.password, isHere);
        } else {
          _problem.show(words);
        }
    }
  }

  void _start() => unawaited(
    _sending.run(() async {
      final typed = _typed(password: true, code: false);
      if (typed == null) return;
      final outcome = await ref.read(twoStepWritesProvider).start(password: typed.password);
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          _goTo(setup: data);
          _follow(_heading);
        case Refused():
          _refused(outcome);
        case Dropped():
      }
    }),
  );

  void _confirm() => unawaited(
    _sending.run(() async {
      final typed = _typed(password: false, code: true);
      if (typed == null) return;
      final outcome = await ref.read(twoStepWritesProvider).confirm(code: typed.code);
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          _showCodes(data.recoveryCodes);
        case Refused():
          _refused(outcome);
        case Dropped():
      }
    }),
  );

  void _makeCodes() => unawaited(
    _sending.run(() async {
      final typed = _typed(password: true, code: true);
      if (typed == null) return;
      final outcome = await ref.read(twoStepWritesProvider).newCodes(password: typed.password, code: typed.code);
      if (!mounted) return;
      switch (outcome) {
        case Done(:final data):
          _showCodes(data.recoveryCodes);
        case Refused():
          _refused(outcome);
        case Dropped():
      }
    }),
  );

  void _turnOff() => unawaited(
    _sending.run(() async {
      final typed = _typed(password: true, code: true);
      if (typed == null) return;
      final outcome = await ref.read(twoStepWritesProvider).turnOff(password: typed.password, code: typed.code);
      if (!mounted) return;
      switch (outcome) {
        case Done():
          _goTo();
          _follow(_place);
          announce(context.l10n.twoStepOff);
        case Refused():
          _refused(outcome);
        case Dropped():
      }
    }),
  );

  void _showCodes(List<String> codes) {
    _goTo(codes: codes);
    _follow(_heading);
    announce(context.l10n.twoStepOn);
  }

  /// "Cancel" and "Done".
  void _close() {
    if (_sending.busy) return;
    _goTo();
    _follow(_place);
  }

  /// Moves the keyboard to [target] in the step that just came, and the page to its start: a step can be much shorter or
  /// taller than the one before, and the recovery codes show only once.
  void _follow(FocusNode target) {
    moveKeyboard(target, scope: _place);
    void afterFrame(VoidCallback then) => WidgetsBinding.instance
      ..addPostFrameCallback((_) => then())
      ..scheduleFrame();
    // [moveKeyboard] puts the page back where it was after the first frame.
    afterFrame(
      () => afterFrame(() {
        final step = mounted ? _place.context?.findRenderObject() : null;
        if (step is! RenderBox || !keyboardStillIn(_place)) return;
        step.showOnScreen();
        // The title of the panel is above the step. It wins when the window is too low for all.
        step.showOnScreen(rect: Rect.fromLTRB(0, -72, step.size.width, 48));
      }),
    );
  }

  void _open(_Form form) {
    _goTo(form: form);
    _problem.focusAfterAnswer(_Field.password);
  }

  void _changeKind() {
    if (_sending.busy) return;
    _code.clear();
    _problem.changed(_Field.code);
    setState(() => _kind = _kind.other);
    _problem.focusAfterAnswer(_Field.code);
  }

  /// It was turned on or off in another window: what was open is about the state before.
  void _onChange(bool? before, bool? now) {
    if (before == null || now == null || _sending.busy || (_setup == null && _form == null)) return;
    _goTo();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final title = texts.twoStepTitle;
    if (ref.watch(isPublicDemoProvider)) {
      return Panel(id: 'two-step', number: widget.number, title: title, child: const DemoNote('two-step'));
    }
    if (!ref.watch(serverHasProvider(ServerFeature.twoStep))) {
      return Panel(id: 'two-step', number: widget.number, title: title, child: const ServerTooOldNote('two-step'));
    }
    final state = ref.watch(myTwoStepProvider);
    ref.listen<bool?>(myTwoStepProvider.select((answer) => answer.data?.enabled), _onChange);
    return Panel(
      id: 'two-step',
      number: widget.number,
      title: title,
      child: FocusPlace(
        node: _place,
        // The group of the passwords stays while one step takes the place of another: see [PasswordAgainField].
        child: PasswordGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: ListRead(
            id: 'two-step.state',
            answer: state,
            loading: texts.twoStepLoading,
            failed: texts.twoStepLoadFailed,
            retry: texts.sessionRetry,
            onRetry: ref.read(myTwoStepProvider.notifier).tryAgain,
            place: _place,
            builder: (context, state) => ListenableBuilder(
              listenable: Listenable.merge([_problem, _sending]),
              builder: (context, _) => _content(texts, state),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(AppLocalizations texts, TwoStep state) {
    if (_codes case final codes?) return RecoveryCodesOnce(codes, heading: _heading, onDone: _close);
    if (_setup case final setup?) {
      return _step(
        [TwoStepKey(setup, heading: _heading), _codeField(texts, _confirm)],
        [_main('confirm', texts.twoStepConfirmKey, _confirm), _cancel(texts)],
      );
    }
    final body = context.type.body;
    if (!state.enabled) {
      return _step(
        [ArcadeText(texts.twoStepOffText, style: context.type.bodyDim), _passwordField(texts, _start)],
        [_main('on', texts.twoStepTurnOnKey, _start)],
      );
    }
    final left = state.recoveryCodesLeft;
    final isOn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ArcadeSpace.s1,
      children: [
        ArcadeText(texts.twoStepOn, style: context.type.bodyStrong),
        if (left != null) ArcadeText(texts.twoStepCodesLeft(count: left), style: body),
      ],
    );
    return switch (_form) {
      null => _step(
        [isOn],
        [
          _key('new-codes', texts.twoStepNewCodesKey, () => _open(_Form.newCodes)),
          _key('turn-off', texts.twoStepTurnOffKey, () => _open(_Form.turnOff)),
        ],
      ),
      _Form.newCodes => _step(
        [
          isOn,
          ArcadeText(texts.twoStepNewCodesText, style: body),
          _passwordField(texts, _makeCodes),
          _codeField(texts, _makeCodes),
        ],
        [_main('new-codes.confirm', texts.twoStepNewCodesKey, _makeCodes), _cancel(texts)],
      ),
      _Form.turnOff => _step(
        [
          isOn,
          ArcadeText(texts.twoStepTurnOffText, style: body),
          _passwordField(texts, _turnOff),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ArcadeSpace.s3,
            children: [
              _codeField(texts, _turnOff),
              CodeKindKey(id: 'two-step.kind', kind: _kind, busy: _sending.busy, onPressed: _changeKind),
            ],
          ),
        ],
        [_main('turn-off.confirm', texts.twoStepTurnOffKey, _turnOff), _cancel(texts)],
      ),
    };
  }

  /// What a step says and asks, then what is wrong, then its keys.
  Widget _step(List<Widget> parts, List<Widget> keys) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: ArcadeSpace.s4, children: parts),
      NoteRegion(
        id: 'two-step',
        gap: ArcadeSpace.s3,
        child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
      ),
      const SizedBox(height: ArcadeSpace.s4),
      Padding(
        padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
        child: Wrap(spacing: 14, runSpacing: 14, children: keys),
      ),
    ],
  );

  Widget _main(String id, String label, VoidCallback onPressed) =>
      _key(id, label, onPressed, variant: ButtonVariant.primary);

  Widget _cancel(AppLocalizations texts) => _key('cancel', texts.placesCancelKey, _close);

  Widget _key(String id, String label, VoidCallback onPressed, {ButtonVariant variant = ButtonVariant.quiet}) =>
      ArcadeButton(
        // A key of the next step is another key.
        key: ValueKey(id),
        id: 'two-step.$id',
        label: label,
        variant: variant,
        busy: _sending.busy,
        onPressed: onPressed,
      );

  Widget _passwordField(AppLocalizations texts, VoidCallback onSubmitted) => PasswordAgainField(
    id: 'two-step.password',
    hint: texts.twoStepPasswordHint,
    controller: _password,
    focusNode: _problem.node(_Field.password),
    error: _problem.at(_Field.password),
    busy: _sending.busy,
    onChanged: () => _problem.changed(_Field.password),
    onSubmitted: onSubmitted,
  );

  Widget _codeField(AppLocalizations texts, VoidCallback onSubmitted) => CodeField(
    id: 'two-step.code',
    kind: _kind,
    controller: _code,
    focusNode: _problem.node(_Field.code),
    error: _problem.at(_Field.code),
    busy: _sending.busy,
    onChanged: () => _problem.changed(_Field.code),
    onSubmitted: onSubmitted,
  );
}
