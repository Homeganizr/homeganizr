import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/server/server_origin.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import '../gone.dart';
import '../places/places_states.dart';
import 'label_code.dart';
import 'label_pdf.dart' deferred as pdf;
import 'label_printer.dart';

/// The label of one place, to print and stick on it: a code that opens the place, its name and its path.
class LabelScreen extends ConsumerWidget {
  const LabelScreen({super.key, required this.placeId});

  final String placeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(householdPlacesProvider);
    final tree = places.data;
    final place = tree?.find(placeId);
    return ShellPage(
      onBack: () => context.go(place == null ? '/things' : '/things/$placeId'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlacesNote(places),
          if (tree == null)
            PlacesNotRead(places)
          else if (place == null)
            Gone(id: 'things', title: context.l10n.placesGone, action: context.l10n.placesGoneAction)
          else
            _Label(key: ValueKey(placeId), place: place, path: tree.pathTo(placeId)),
        ],
      ),
    );
  }
}

class _Label extends ConsumerStatefulWidget {
  const _Label({super.key, required this.place, required this.path});

  final Place place;
  final List<Place> path;

  @override
  ConsumerState<_Label> createState() => _LabelState();
}

class _LabelState extends ConsumerState<_Label> {
  final _work = OnceGuard();
  late final _code = LabelCode(labelAddress(widget.place.id, origin: ref.read(serverOriginProvider)!));
  final _saveKey = GlobalKey();
  late final LabelPrinter _printer;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // Taken now: `dispose` cannot read it any more.
    _printer = ref.read(labelPrinterProvider);
  }

  @override
  void dispose() {
    // The last label leaves the page with the screen, and so when the session ends.
    _printer.forget();
    _work.dispose();
    super.dispose();
  }

  String get _path => pathText(widget.path.map((step) => step.name));

  /// Where the key is on the screen.
  Rect get _saveRect {
    final key = _saveKey.currentContext!.findRenderObject()! as RenderBox;
    return key.localToGlobal(Offset.zero) & key.size;
  }

  /// Makes the file of the label as it is now, and hands it on.
  Future<void> _make(FutureOr<void> Function(Uint8List file, String fileName) then) => _work.run(() async {
    setState(() => _failed = false);
    final name = widget.place.name;
    final type = context.type;
    final colors = context.colors;
    try {
      await pdf.loadLibrary();
      final file = await pdf.labelPdf(code: _code, name: name, path: _path, type: type, colors: colors);
      if (mounted) await then(file, '${name.replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), ' ').trim()}.pdf');
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  });

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    final type = context.type;
    final back = '/things/${widget.place.id}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeSpace.s4),
          child: ArcadeButton.link(
            id: 'label.back',
            label: widget.place.name,
            icon: ArcadeIcons.back,
            size: ButtonSize.sm,
            url: back,
            onPressed: () => context.go(back),
          ),
        ),
        ShellHead(
          texts.labelTitle,
          eyebrow: texts.labelEyebrow,
          sub: texts.labelText,
          look: HeadingLook.h1,
          showAdd: false,
        ),
        PageSection(
          id: 'label',
          label: widget.place.name,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(color: colors.surfaceLabel, borderRadius: BorderRadius.circular(ArcadeRadius.md)),
            child: Column(
              spacing: 14,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: LabelCodeView(_code, label: texts.labelCode),
                ),
                Semantics(
                  container: true,
                  identifier: 'heading.label',
                  header: true,
                  headingLevel: 2,
                  child: ArcadeText(
                    widget.place.name,
                    textAlign: TextAlign.center,
                    style: type.display(24, height: 1.15, color: colors.textOnLabel),
                  ),
                ),
                ArcadeText(
                  _path,
                  textAlign: TextAlign.center,
                  style: type.body.copyWith(color: colors.textOnLabel),
                ),
              ],
            ),
          ),
        ),
        NoteRegion(id: 'label', gap: ArcadeSpace.s4, child: _failed ? Note(texts.labelFailed) : null),
        Padding(
          padding: const EdgeInsets.only(top: ArcadeSpace.s5, right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: ListenableBuilder(
            listenable: _work,
            builder: (context, _) => Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                ArcadeButton(
                  id: 'label.print',
                  label: texts.labelPrint,
                  variant: ButtonVariant.primary,
                  busy: _work.busy,
                  onPressed: () => unawaited(_make((file, name) => _printer.print(file, fileName: name))),
                ),
                ArcadeButton(
                  key: _saveKey,
                  id: 'label.download',
                  label: ref.watch(labelPrinterProvider).shares ? texts.labelShare : texts.labelDownload,
                  busy: _work.busy,
                  onPressed: () =>
                      unawaited(_make((file, name) => _printer.save(file, fileName: name, from: _saveRect))),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
