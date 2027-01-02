import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../core/server/server_feature.dart';
import '../../core/server/server_health.dart';
import '../../design/design.dart';
import '../../shell/demo_note.dart';
import '../../shell/password.dart';
import '../../shell/password_again.dart';
import '../../shell/password_controller.dart';
import '../../shell/server_too_old_note.dart';
import '../../shell/shell.dart';
import 'me_writes.dart';
import 'panel_key.dart';

enum _Field { current, next }

/// "Password": the current one, then a new one. Both live in their fields until the request goes.
class PasswordPanel extends ConsumerStatefulWidget {
  const PasswordPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<PasswordPanel> createState() => _PasswordPanelState();
}

class _PasswordPanelState extends ConsumerState<PasswordPanel> {
  final _place = FocusPlace.placeNode('password');
  final _current = PasswordController();
  final _next = PasswordController();
  final _problem = FormProblem(_Field.values);
  final _saving = OnceGuard();
  bool _changed = false;

  @override
  void dispose() {
    _place.dispose();
    _current.dispose();
    _next.dispose();
    _problem.dispose();
    _saving.dispose();
    super.dispose();
  }

  void _save() => unawaited(
    _saving.run(() async {
      readBrowserFields();
      _problem.clear();
      if (_changed) setState(() => _changed = false);
      final texts = context.l10n;
      if (passwordAgainProblem(texts, _current.text) case final wrong?) return _problem.show(wrong, _Field.current);
      if (_next.text.isEmpty) return _problem.show(texts.screensSetupPasswordHint, _Field.next);
      if (newPasswordProblem(_next.text) case final problem?) {
        return _problem.show(texts.passwordProblem(problem), _Field.next);
      }
      final outcome = await ref.read(meWritesProvider).password(current: _current.text, next: _next.text);
      if (!mounted) return;
      switch (outcome) {
        case Done():
          // Now the password manager may keep the new one. The browser answers this by closing the text field in use, so
          // not while another form is typed in.
          if (keyboardStillIn(_place)) TextInput.finishAutofillContext();
          _current.clear();
          _next.clear();
          setState(() => _changed = true);
          announce(context.l10n.passwordChanged);
        case Refused(:final words, :final code):
          final isHere = keyboardStillIn(_place);
          if (passwordRefusal(texts, outcome, failed: texts.passwordFailed) case final refused?) {
            _current.clear();
            _problem.show(refused, _Field.current, isHere);
          } else {
            _problem.show(words ?? texts.passwordFailed, code == 'password_too_short' ? _Field.next : null, isHere);
          }
        case Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    if (ref.watch(isPublicDemoProvider)) {
      return Panel(
        id: 'password',
        number: widget.number,
        title: texts.passwordTitle,
        child: const DemoNote('password'),
      );
    }
    if (!ref.watch(serverHasProvider(ServerFeature.changePassword))) {
      return Panel(
        id: 'password',
        number: widget.number,
        title: texts.passwordTitle,
        child: const ServerTooOldNote('password'),
      );
    }
    return Panel(
      id: 'password',
      number: widget.number,
      title: texts.passwordTitle,
      child: FocusPlace(
        node: _place,
        child: ListenableBuilder(
          listenable: Listenable.merge([_problem, _saving]),
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArcadeText(texts.passwordNote, style: context.type.bodyDim),
              const SizedBox(height: ArcadeSpace.s4),
              PasswordGroup(
                // Only a password that was accepted is worth keeping: see _save.
                onDisposeAction: AutofillContextAction.cancel,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    _field(texts, _Field.current, _current, label: texts.passwordCurrentLabel),
                    _field(
                      texts,
                      _Field.next,
                      _next,
                      label: texts.screensResetPassword,
                      hint: texts.screensSetupPasswordHint,
                    ),
                  ],
                ),
              ),
              NoteRegion(
                id: 'password',
                gap: ArcadeSpace.s3,
                child: _problem.general == null ? null : Note(_problem.general!, look: NoteLook.field),
              ),
              if (_changed)
                Padding(
                  padding: const EdgeInsets.only(top: ArcadeSpace.s3),
                  child: ArcadeText(texts.passwordChanged, style: context.type.body),
                ),
              const SizedBox(height: ArcadeSpace.s4),
              PanelKey(id: 'password.save', label: texts.passwordSaveKey, busy: _saving.busy, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    AppLocalizations texts,
    _Field field,
    PasswordController controller, {
    required String label,
    String? hint,
  }) => FreshPasswordField(
    controller: controller,
    focusNode: _problem.node(field),
    builder: (node) => PasswordField(
      id: 'password.${field.name}',
      label: label,
      words: texts.showHidePassword,
      hint: hint,
      hintBefore: true,
      controller: controller,
      focusNode: node,
      error: _problem.at(field),
      busy: _saving.busy,
      isNew: field == _Field.next,
      textInputAction: TextInputAction.go,
      onChanged: (_) => _problem.changed(field),
      onSubmitted: (_) {
        _problem.focus(field);
        _save();
      },
    ),
  );
}
