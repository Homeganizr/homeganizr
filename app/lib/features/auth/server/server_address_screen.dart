import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/form/form_problem.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/server/server_address.dart';
import '../../../core/server/server_check.dart';
import '../../../core/server/server_origin.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../form_note.dart';
import '../press_start.dart';

enum _Field { address }

/// Asks a phone for the address of its server: the first screen after the installation. It keeps an address only after
/// a Homeganizr server has answered there. A browser never shows it.
class ServerAddressScreen extends ConsumerStatefulWidget {
  const ServerAddressScreen({super.key});

  @override
  ConsumerState<ServerAddressScreen> createState() => _ServerAddressScreenState();
}

class _ServerAddressScreenState extends ConsumerState<ServerAddressScreen> {
  late final _address = TextEditingController(text: ref.read(serverOriginProvider)?.replaceFirst('https://', ''));
  final _node = FocusNode();
  final _checking = OnceGuard();

  /// Cancelled when the member leaves: a change of server that still waits is then given up.
  final _left = CancelToken();
  FormNote<_Field>? _note;

  @override
  void dispose() {
    _left.cancel();
    _address.dispose();
    _node.dispose();
    _checking.dispose();
    super.dispose();
  }

  void _show(String Function(AppLocalizations texts) words) {
    setState(() => _note = FormNote(words, field: _Field.address));
    focusWhenAnswered(_node);
  }

  void _submit() {
    if (_checking.busy) return;
    if (_address.text.trim().isEmpty) return _show((texts) => texts.serverMissing);
    switch (readServerAddress(_address.text)) {
      case NoAddress():
        _show((texts) => texts.serverNotAnAddress);
      case OpenAddress():
        _show((texts) => texts.serverMustBeHttps);
      case GoodAddress(:final origin):
        setState(() => _note = null);
        unawaited(_checking.run(() => _try(origin)));
    }
  }

  Future<void> _try(String origin) async {
    final answer = await ref.read(serverCheckProvider)(origin);
    if (!mounted) return;
    switch (answer) {
      case ServerAnswer.ready:
        await _keep(origin);
      case ServerAnswer.none:
        _show((texts) => texts.serverNone);
      case ServerAnswer.untrusted:
        _show((texts) => texts.serverUntrusted);
      case ServerAnswer.elsewhere:
        _show((texts) => texts.serverElsewhere);
      case ServerAnswer.other:
        _show((texts) => texts.serverOther);
      case ServerAnswer.notReady:
        _show((texts) => texts.serverNotReady);
    }
  }

  Future<void> _keep(String origin) async {
    final session = ref.read(sessionProvider.notifier);
    if (origin == ref.read(serverOriginProvider)) {
      // The same server answers again: the member is perhaps still signed in there.
      unawaited(session.refresh());
    } else {
      await session.moveTo(origin, abandoned: _left);
      if (!mounted) return;
    }
    context.go('/now');
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final gaps = AuthGaps.compact(context);
    return AuthLayout(
      onBack: ref.watch(serverOriginProvider) == null ? null : () => context.go('/now'),
      title: texts.serverTitle,
      intro: texts.serverIntro,
      strongIntro: true,
      children: [
        FormNoteRegion(id: 'server', note: _note, above: gaps.form, below: gaps.field),
        ListenableBuilder(
          listenable: _checking,
          builder: (context, _) => ArcadeTextInput(
            busy: _checking.busy,
            id: 'address',
            label: texts.serverAddress,
            placeholder: texts.serverPlaceholder,
            controller: _address,
            focusNode: _node,
            invalidBecause: _note.about(_Field.address, texts),
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) {
              focusAtEnter(_node);
              _submit();
            },
          ),
        ),
        SizedBox(height: gaps.start),
        PressStart(texts.screensSignInPress),
        SizedBox(height: gaps.press),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: ListenableBuilder(
            listenable: _checking,
            builder: (context, _) => ArcadeButton(
              id: 'server',
              label: texts.serverSubmit,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              block: true,
              busy: _checking.busy,
              onPressed: _submit,
            ),
          ),
        ),
        if (ref.watch(serverOriginProvider) != null) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: TextLink(texts.serverBack, id: 'back', url: '/now', onPressed: () => context.go('/now')),
          ),
        ],
        const SizedBox(height: 26),
        const DashedRule(),
        const SizedBox(height: 18),
        ArcadeText(texts.serverHelp, style: context.type.small),
      ],
    );
  }
}
