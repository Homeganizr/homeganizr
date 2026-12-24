import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import 'counting.dart';

/// Says that a count was refused or may not have been saved. A screen with [CountNote] is one that counts: when it is
/// left, what is pending is sent.
class CountNote extends ConsumerStatefulWidget {
  const CountNote({super.key});

  @override
  ConsumerState<CountNote> createState() => _CountNoteState();
}

class _CountNoteState extends ConsumerState<CountNote> {
  late final Counting _counting;
  CountProblem? _seen;

  @override
  void initState() {
    super.initState();
    _counting = ref.read(countingProvider.notifier);
    _show(ref.read(countingProvider));
  }

  @override
  void dispose() {
    final (counting, seen) = (_counting, _seen);
    // Other widgets hear of it, and must not while the tree is being taken down.
    scheduleMicrotask(() {
      if (!counting.isOpen) return;
      counting.leave();
      // A note about a count is for whoever saw it.
      if (seen != null) counting.dismiss(seen);
    });
    super.dispose();
  }

  void _show(CountProblem? problem) {
    if (problem == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Below a long list it would be off screen, and it counts as seen.
      context.findRenderObject()?.showOnScreen();
      _seen = problem;
      _counting.saw(problem);
    });
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    ref.listen(countingProvider, (_, problem) => _show(problem));
    return NoteRegion(
      id: 'count',
      gap: ArcadeSpace.s3,
      child: switch (ref.watch(countingProvider)) {
        CountProblem(:final name, :final reason) => Note(switch (reason) {
          CountRefusal.range => texts.itemsCountRange(name: name),
          CountRefusal.notCounted => texts.itemsCountNone(name: name),
          CountRefusal.gone => texts.itemsCountGone(name: name),
          CountRefusal.failed => texts.itemsCountFailed(name: name),
        }, look: NoteLook.field),
        null => null,
      },
    );
  }
}
