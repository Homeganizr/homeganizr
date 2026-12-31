import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/api/gen/homeganizr_api.dart' show TwoStepSetup;
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'copy_secret_key.dart';

/// The key for the authenticator app, as a QR code and as text. It belongs to the state of the panel, which takes this
/// view away when the key is confirmed or given up.
class TwoStepKey extends StatefulWidget {
  const TwoStepKey(this.setup, {super.key, required this.heading});

  final TwoStepSetup setup;

  /// The heading's node, for the panel to move the focus to. Make it with `skipTraversal: true`.
  final FocusNode heading;

  @override
  State<TwoStepKey> createState() => _TwoStepKeyState();
}

class _TwoStepKeyState extends State<TwoStepKey> {
  final _secret = SecretOnScreen()..shows = true;
  late final _squares = QrSquares(widget.setup.uri);
  final _opening = OnceGuard();
  bool _notOpened = false;

  @override
  void dispose() {
    _secret.shows = false;
    _opening.dispose();
    super.dispose();
  }

  /// "ABCD EFGH": a person reads and types it in groups. An authenticator app takes it with and without the spaces.
  static String _inGroups(String key) => key.replaceAllMapped(RegExp('.{4}(?=.)'), (group) => '${group[0]} ');

  void _open() => unawaited(
    _opening.run(() async {
      setState(() => _notOpened = false);
      final opened = await openAuthenticator(widget.setup.uri);
      if (mounted) setState(() => _notOpened = !opened);
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OnceHeading(texts.twoStepSetupTitle, node: widget.heading),
        ArcadeText(texts.twoStepSetupText, style: context.type.body),
        const SizedBox(height: ArcadeSpace.s4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: QrCodeView(_squares, id: 'two-step', label: texts.twoStepQrLabel),
          ),
        ),
        const SizedBox(height: ArcadeSpace.s4),
        ArcadeTextInput(
          id: 'two-step.key',
          label: texts.twoStepKeyLabel,
          initialValue: _inGroups(widget.setup.secret),
          readOnly: true,
          wraps: true,
          autocorrect: false,
        ),
        const SizedBox(height: ArcadeSpace.s3),
        ListenableBuilder(
          listenable: _opening,
          builder: (context, _) => CopySecretKey(
            id: 'two-step.copy',
            secret: widget.setup.secret,
            others: [
              // The app that makes the codes is often on this same phone, which cannot scan its own screen.
              if (!kIsWeb)
                ArcadeButton(
                  id: 'two-step.open',
                  label: texts.twoStepOpenKey,
                  size: ButtonSize.sm,
                  busy: _opening.busy,
                  onPressed: _open,
                ),
            ],
          ),
        ),
        NoteRegion(
          id: 'two-step.open',
          gap: ArcadeSpace.s3,
          child: _notOpened ? Note(texts.twoStepOpenFailed, look: NoteLook.field) : null,
        ),
      ],
    );
  }
}

/// The recovery codes, shown once. They belong to the state of the panel, which forgets them at "Done".
class RecoveryCodesOnce extends StatefulWidget {
  const RecoveryCodesOnce(this.codes, {super.key, required this.heading, required this.onDone});

  final List<String> codes;

  /// See [TwoStepKey.heading].
  final FocusNode heading;
  final VoidCallback onDone;

  @override
  State<RecoveryCodesOnce> createState() => _RecoveryCodesOnceState();
}

class _RecoveryCodesOnceState extends State<RecoveryCodesOnce> {
  final _secret = SecretOnScreen()..shows = true;

  @override
  void dispose() {
    _secret.shows = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    return PageSection(
      id: 'two-step-codes',
      label: texts.twoStepCodesTitle,
      child: Face(
        look: FaceLook(face: colors.surfaceWell, edge: colors.stateLit, shadows: [CssShadow.glow(colors.actionGlow)]),
        padding: const EdgeInsets.all(ArcadeSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _OnceHeading(texts.twoStepCodesTitle, node: widget.heading),
            ArcadeText(texts.twoStepCodesText, style: context.type.body),
            const SizedBox(height: ArcadeSpace.s4),
            Wrap(
              spacing: ArcadeSpace.s5,
              runSpacing: ArcadeSpace.s2,
              children: [
                for (final (index, code) in widget.codes.indexed)
                  Semantics(
                    container: true,
                    identifier: 'text.two-step.code.${index + 1}',
                    child: ArcadeText(code, style: context.type.bodyStrong),
                  ),
              ],
            ),
            const SizedBox(height: ArcadeSpace.s4),
            CopySecretKey(id: 'two-step.codes.copy', secret: widget.codes.join('\n')),
            const SizedBox(height: ArcadeSpace.s4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'two-step.codes.done',
                  label: texts.agentsOnceDoneKey,
                  variant: ButtonVariant.primary,
                  onPressed: widget.onDone,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnceHeading extends StatelessWidget {
  const _OnceHeading(this.words, {required this.node});

  final String words;
  final FocusNode node;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: ArcadeSpace.s3),
    child: FocusTarget(node: node, child: SmallLabel(words, headingLevel: 3)),
  );
}
