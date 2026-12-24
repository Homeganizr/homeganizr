import 'package:flutter/widgets.dart';

import '../../../core/query/query.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';

/// What a list in a panel shows before it is there: a loading line, then, after a failed read, a line with "Try again".
/// With data it shows [builder], also when a later read failed.
///
/// The key keeps its place and its focus while the next read is on its way. Once that read brings the list, the key is
/// gone: if the keyboard was on it, it goes to [place].
class ListRead<T extends Object> extends StatefulWidget {
  const ListRead({
    super.key,
    required this.id,
    required this.answer,
    required this.loading,
    required this.failed,
    required this.retry,
    required this.onRetry,
    required this.builder,
    this.place,
    this.framed = false,
  });

  /// For tests: `loading.<id>`, `note.<id>` and `button.<id>.retry`.
  final String id;
  final Answer<T> answer;

  /// The words: "Reading…", "… could not be read." and "Try again".
  final String loading;
  final String failed;
  final String retry;

  /// The query's `tryAgain`.
  final VoidCallback onRetry;
  final Widget Function(BuildContext context, T data) builder;

  /// The node of the [FocusPlace] around the list.
  final FocusNode? place;

  /// The failure stands in the dashed frame of [EmptyState], as in Members. Otherwise it is a plain line.
  final bool framed;

  @override
  State<ListRead<T>> createState() => _ListReadState<T>();
}

class _ListReadState<T extends Object> extends State<ListRead<T>> {
  final _key = FocusNode(debugLabel: 'try again');

  @override
  void didUpdateWidget(ListRead<T> old) {
    super.didUpdateWidget(old);
    final place = widget.place;
    if (old.answer.data == null && widget.answer.data != null && _key.hasFocus && place != null) {
      moveKeyboard(place, scope: place);
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.answer.data;
    if (data != null) return widget.builder(context, data);
    final failed = widget.answer.failure != null;
    final retry = ArcadeButton(
      id: '${widget.id}.retry',
      label: widget.retry,
      size: ButtonSize.sm,
      focusNode: _key,
      busy: widget.answer.reading,
      onPressed: widget.onRetry,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!failed) LoadingLine(widget.loading, id: widget.id),
        NoteRegion(
          id: widget.id,
          child: !failed
              ? null
              : widget.framed
              ? EmptyState(widget.failed, action: retry)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: ArcadeSpace.s3,
                  children: [
                    ArcadeText(widget.failed, style: context.type.body),
                    Padding(
                      padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                      child: retry,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
