import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/l10n.dart';
import '../core/l10n/language.dart';
import '../core/query/paged_query.dart';
import '../design/design.dart';

/// Stands above the content, always, and says when a later read failed: the content stays. Without content it says
/// nothing, because [NotRead] does.
///
/// ```dart
/// ReadFailedNote(id: 'now', answer: answer, failed: texts.screensNowLoadFailed, tryAgain: tryAgain),
/// if (answer.data case final now?)
///   …
/// else
///   NotRead(id: 'now', answer: answer, loading: …, failed: texts.screensNowLoadFailed, tryAgain: tryAgain),
/// ```
///
/// A next page that could not be read is left to the "Show more" key.
class ReadFailedNote extends ConsumerWidget {
  const ReadFailedNote({
    super.key,
    required this.id,
    required this.answer,
    required this.failed,
    required this.tryAgain,
    this.retryNode,
  });

  /// Its names for tests: `note.<id>` and `button.<id>.retry`. [NotRead] has the same [id].
  final String id;
  final Answer<Object> answer;

  /// "… could not be read.", for when the server gave no words of its own.
  final String failed;

  /// The query's `tryAgain`.
  final VoidCallback tryAgain;

  /// The focus of "Try again". It can be the node of the [NotRead] too: the two keys are never there together.
  final FocusNode? retryNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = switch (answer) {
      Answer(data: null) || Answer<Pages<Object>>(moreFailed: true) => null,
      _ => errorView(answer, ref.watch(currentLanguageProvider)),
    };
    return NoteRegion(
      id: id,
      child: error == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
              child: Note(
                error.words ?? failed,
                look: NoteLook.field,
                action: _TryAgain(id, busy: error.retrying, onPressed: tryAgain, focusNode: retryNode),
              ),
            ),
    );
  }
}

/// Stands in the place of the content while there is none: it is being read, or the read failed.
class NotRead extends ConsumerWidget {
  const NotRead({
    super.key,
    required this.id,
    required this.answer,
    required this.loading,
    required this.failed,
    required this.tryAgain,
    this.retryNode,
    this.icon,
  });

  /// Its names for tests: `loading.<id>` and `button.<id>.retry`.
  final String id;
  final Answer<Object> answer;

  /// "Reading …"
  final String loading;

  /// See [ReadFailedNote.failed].
  final String failed;

  /// The query's `tryAgain`.
  final VoidCallback tryAgain;

  /// See [ReadFailedNote.retryNode].
  final FocusNode? retryNode;

  /// Above the words of the failure.
  final ArcadeIcons? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    if (error == null) return LoadingLine(loading, id: id);
    return EmptyState(
      error.words ?? failed,
      icon: icon,
      action: _TryAgain(id, busy: error.retrying, onPressed: tryAgain, focusNode: retryNode),
    );
  }
}

class _TryAgain extends StatelessWidget {
  const _TryAgain(this.id, {required this.busy, required this.onPressed, this.focusNode});

  final String id;
  final bool busy;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => ArcadeButton(
    id: '$id.retry',
    label: context.l10n.sessionRetry,
    size: ButtonSize.sm,
    busy: busy,
    focusNode: focusNode,
    onPressed: onPressed,
  );
}
