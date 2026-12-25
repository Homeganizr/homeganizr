import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/query.dart';
import '../../../design/design.dart';
import 'search_query.dart';

/// How long typing must stop before the search is sent: the server limits searches.
const searchQuiet = Duration(milliseconds: 300);

/// What is searched for a typed text: no spaces around it, and no more than the server takes.
String searchTerm(String typed) => String.fromCharCodes(typed.trim().runes.take(searchLimit));

/// The answer to the search [term] of the whole household, for the Find field of Things and for the item choice. It asks
/// the server once typing has stopped, says that it searches, that it failed or that there are more, and draws the
/// results with [rows]. Earlier results stay on screen while the next ones load.
///
/// Keep it on the page only while something is searched: it then starts empty.
class SearchAnswer extends ConsumerStatefulWidget {
  const SearchAnswer({super.key, required this.term, this.atOnce = false, required this.rows, required this.none});

  /// From [searchTerm], and not empty.
  final String term;

  /// The term was not typed (an address, Back): it is asked without waiting.
  final bool atOnce;

  /// The results, one at least.
  final Widget Function(List<SearchResult> results) rows;

  /// In their place when nothing has that name.
  final Widget none;

  @override
  ConsumerState<SearchAnswer> createState() => _SearchAnswerState();
}

class _SearchAnswerState extends ConsumerState<SearchAnswer> {
  Timer? _quiet;

  /// What is asked of the server.
  String _asked = '';

  /// The last results.
  SearchResults? _last;

  /// The search and the number that were said last.
  (String, int)? _said;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(SearchAnswer old) {
    super.didUpdateWidget(old);
    if (old.term != widget.term) _ask();
  }

  @override
  void dispose() {
    _quiet?.cancel();
    super.dispose();
  }

  void _ask() {
    _quiet?.cancel();
    if (widget.atOnce) {
      _asked = widget.term;
    } else if (widget.term != _asked) {
      _quiet = Timer(searchQuiet, () => setState(() => _asked = widget.term));
    }
  }

  /// A screen reader hears how many there are, once for each answer that is another number or another search.
  void _sayCount(int count) {
    if (_said == (_asked, count)) return;
    _said = (_asked, count);
    final words = context.l10n.findCount(count: count);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? announce(words) : null);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final asked = _asked;
    final answer = asked.isEmpty ? const Answer<SearchResults>() : ref.watch(foundThingsProvider(asked));
    if (answer.data case final data?) _last = data;
    final failure = answer.failure;
    final found = failure == null ? _last : null;

    // The results on screen answer what is typed now.
    final current = widget.term == asked && failure == null && answer.data != null;
    if (current) _sayCount(found!.results.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoteRegion(
          id: 'find',
          child: failure == null
              ? null
              : Note(
                  failure is ServerMessage && failure.status == 429 ? texts.findLimited : texts.findFailed,
                  look: NoteLook.field,
                  action: ArcadeButton(
                    id: 'find.retry',
                    label: texts.findRetry,
                    size: ButtonSize.sm,
                    busy: answer.reading,
                    onPressed: () => ref.read(foundThingsProvider(asked).notifier).tryAgain(),
                  ),
                ),
        ),
        if (failure == null && !current)
          Padding(
            padding: EdgeInsets.only(bottom: found == null ? 0 : ArcadeSpace.s3),
            child: LoadingLine(texts.findSearching, id: 'find'),
          ),
        if (found != null && found.results.isNotEmpty) widget.rows(found.results),
        if (current && found!.results.isEmpty) widget.none,
        if (current && found!.more)
          Padding(
            padding: const EdgeInsets.only(top: ArcadeSpace.s3),
            child: Note(texts.findMore, look: NoteLook.field),
          ),
      ],
    );
  }
}
