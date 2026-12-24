import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/query.dart';
import '../../../design/design.dart';
import '../pictures/thumb.dart';
import 'search_query.dart';

/// How long typing must stop before the search is sent: the server limits searches.
const searchQuiet = Duration(milliseconds: 300);

/// The Find field and, while it holds something, the results in the place of [child]. The search is in the address
/// (`?q=`). The [child] keeps its state meanwhile.
class Find extends ConsumerStatefulWidget {
  const Find({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<Find> createState() => _FindState();
}

class _FindState extends ConsumerState<Find> {
  final _text = TextEditingController();
  final _node = FocusNode(debugLabel: 'Find');
  Timer? _quiet;

  /// The search in the address, as this field last saw or wrote it.
  String? _address;

  /// What is asked of the server: the text of the field once typing has stopped.
  String _asked = '';

  /// The last results, which stay on screen while the next ones load.
  SearchResults? _last;

  /// The search and the number that were said last.
  (String, int)? _said;

  String get _term => String.fromCharCodes(_text.text.trim().runes.take(searchLimit));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final address = GoRouterState.of(context).uri.queryParameters['q'] ?? '';
    if (address == _address) return;
    // It changed from elsewhere: Back, a link.
    _address = address;
    if (address == _text.text) return;
    _text.text = address;
    _quiet?.cancel();
    _ask();
  }

  @override
  void dispose() {
    _quiet?.cancel();
    _text.dispose();
    _node.dispose();
    super.dispose();
  }

  void _ask() {
    _asked = _term;
    if (_asked.isEmpty) _last = _said = null;
  }

  void _typed(String text) {
    _write(text);
    _quiet?.cancel();
    setState(() {
      // An emptied field shows the screen again at once.
      if (_term.isEmpty) return _ask();
      if (_term != _asked) _quiet = Timer(searchQuiet, () => setState(_ask));
    });
  }

  /// Every key takes the place of the last address, so that Back leaves the search as a whole.
  void _write(String text) {
    if (text == _address) return;
    _address = text;
    final here = GoRouterState.of(context).uri;
    final query = {...here.queryParameters}..remove('q');
    if (text.isNotEmpty) query['q'] = text;
    final address = Uri(path: here.path, queryParameters: query.isEmpty ? null : query).toString();
    Router.neglect(context, () => context.go(address));
  }

  void _clear() {
    _text.clear();
    _typed('');
    _node.requestFocus();
  }

  /// The key goes away with the results. The field gets the focus a frame later: when it loses and gets it within one
  /// frame, as with a quick tap, the web engine takes it away again.
  void _clearByKey() {
    _text.clear();
    _typed('');
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(() => mounted ? _node.requestFocus() : null));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape || _text.text.isEmpty) {
      return KeyEventResult.ignored;
    }
    _clear();
    return KeyEventResult.handled;
  }

  /// A screen reader hears how many there are, once for each answer that is another number or another search.
  void _sayCount(String term, int count) {
    if (_said == (term, count)) return;
    _said = (term, count);
    final words = context.l10n.findCount(count: count);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? announce(words) : null);
  }

  @override
  Widget build(BuildContext context) {
    final searching = _term.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              includeSemantics: false,
              onKeyEvent: _onKey,
              child: ArcadeTextInput(
                id: 'find',
                label: context.l10n.findLabel,
                pixelLabel: true,
                placeholder: context.l10n.findPlaceholder,
                prefix: ArcadeIcons.search,
                controller: _text,
                focusNode: _node,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                inputFormatters: [LengthLimitingTextInputFormatter(searchLimit)],
                onChanged: _typed,
                // Flutter takes the focus away from a field at Enter; a browser does not.
                onSubmitted: (_) => _node.requestFocus(),
              ),
            ),
          ),
        ),
        const SizedBox(height: ArcadeSpace.s4),
        if (searching) KeyedSubtree(key: const ValueKey('results'), child: _results(context)),
        ExcludeFocus(
          key: const ValueKey('browse'),
          excluding: searching,
          child: Visibility(visible: !searching, maintainState: true, child: widget.child),
        ),
      ],
    );
  }

  Widget _results(BuildContext context) {
    final texts = context.l10n;
    final asked = _asked;
    final answer = asked.isEmpty ? const Answer<SearchResults>() : ref.watch(foundThingsProvider(asked));
    if (answer.data case final data?) _last = data;
    final failure = answer.failure;
    final found = failure == null ? _last : null;

    // The results on screen answer what is typed now.
    final current = _term == asked && failure == null && answer.data != null;
    if (current) _sayCount(asked, found!.results.length);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.found',
      role: SemanticsRole.region,
      label: texts.findHeading,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(texts.findHeading, id: 'found'),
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
          if (found != null && found.results.isNotEmpty)
            RowList(
              children: [
                for (final result in found.results)
                  if (_ResultRow.canShow(result)) _ResultRow(result, key: ValueKey((result.kind.toJson(), result.id))),
              ],
            ),
          if (current && found!.results.isEmpty)
            EmptyState(
              texts.findEmptyTitle,
              text: texts.findEmptyText,
              icon: ArcadeIcons.things,
              action: ArcadeButton(
                id: 'find.clear',
                label: texts.findClear,
                size: ButtonSize.sm,
                onPressed: _clearByKey,
              ),
            ),
          if (current && found!.more)
            Padding(
              padding: const EdgeInsets.only(top: ArcadeSpace.s3),
              child: Note(texts.findMore, look: NoteLook.field),
            ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow(this.result, {super.key});

  final SearchResult result;

  /// Of a kind that this build knows: another one would open the wrong page.
  static bool canShow(SearchResult result) => result.kind is SearchResultKindKnown;

  @override
  Widget build(BuildContext context) {
    final isItem = result.kind == SearchResultKind.item;
    // An item opens its place, with the item marked there.
    final url = isItem ? '/things/${result.path.last.id}?mark=${result.id}' : '/things/${result.id}';
    return ArcadeRow(
      id: 'found.${result.id}',
      name: result.name,
      url: url,
      onOpen: () => context.go(url),
      leading: isItem ? Thumb(picture: result.picture) : null,
      tags: [if (result.kind == SearchResultKind.place) Tag(context.l10n.findPlaceTag, tint: TagTint.dim)],
      lines: [pathText(result.path.map((place) => place.name))],
    );
  }
}
